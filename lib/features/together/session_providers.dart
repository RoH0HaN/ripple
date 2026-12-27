import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/push/push.dart';
import '../settings/settings_provider.dart';
import '../auth/auth_providers.dart';
import '../library/data/song.dart';
import '../library/library_providers.dart';
import '../player/audio_handler.dart';
import '../player/player_providers.dart';
import 'data/peer_link.dart';
import 'data/shared_queue.dart';
import 'data/sync_engine.dart';
import 'jam_providers.dart';
import 'pairing_providers.dart';
import 'session_ui.dart';

/// The shared session document for our pair, live.
/// null = nobody has started listening together.
final sessionDocProvider = StreamProvider<Map<String, dynamic>?>((ref) {
  final pairing = ref.watch(pairingProvider).value;
  if (pairing == null) return Stream.value(null);
  final doc = FirebaseFirestore.instance.collection('sessions').doc(pairing.id);
  return _keepWatching(() => doc.snapshots().map((s) => s.data()));
});

/// Right after linking, this phone knows about the link a moment before
/// Firestore does, and Firestore refuses to show the couple's session until
/// then. A refusal ends the stream, so try again a few times: else this
/// phone could miss the first invite.
Stream<T> _keepWatching<T>(Stream<T> Function() open) {
  late final StreamController<T> out;
  StreamSubscription<T>? sub;
  Timer? again;
  var refused = 0;

  void watch() {
    sub = open().listen(
      (value) {
        refused = 0;
        out.add(value);
      },
      onError: (Object e, StackTrace stack) {
        sub?.cancel();
        if (++refused > 6) {
          out.addError(e, stack);
          return;
        }
        debugPrint('Together: watching the session failed ($refused): $e');
        again = Timer(Duration(seconds: 2 * refused), watch);
      },
    );
  }

  out = StreamController<T>(
    onListen: watch,
    onCancel: () {
      again?.cancel();
      return sub?.cancel();
    },
  );
  return out.stream;
}

/// A running Listen Together session on this phone:
/// the connection + the engine that shares and syncs the music.
class TogetherSession {
  TogetherSession(this.link, this.sync);
  final PeerLink link;
  final SyncEngine sync;

  /// Host: started again by itself after the connection was lost, waiting
  /// for the partner's phone to come back.
  bool again = false;

  /// Partner: offers "Add to Up Next?" when a song is tapped.
  PlayIntercept? _intercept;
  RippleAudioHandler? _handler;

  Future<void> close({bool endSession = false}) async {
    final handler = _handler;
    if (handler != null && handler.interceptPlay == _intercept) {
      handler.interceptPlay = null;
    }
    await sync.dispose();
    await link.close(endSession: endSession);
  }
}

/// This phone's session (null = not in one).
/// Not autoDispose: it stays up while you browse the app.
final togetherProvider = NotifierProvider<TogetherController, TogetherSession?>(
  TogetherController.new,
);

class TogetherController extends Notifier<TogetherSession?> {
  @override
  TogetherSession? build() {
    ref.onDispose(() {
      if (state != null) {
        debugPrint('Together: session closed (app part disposed)');
      }
      state?.close();
    });
    return null;
  }

  Future<TogetherSession?> _newSession() async {
    final pairing = ref.read(pairingProvider).value;
    final user = ref.read(authUserProvider).value;
    if (pairing == null || user == null) return null;
    final link = PeerLink(
      db: FirebaseFirestore.instance,
      pairId: pairing.id,
      myUid: user.uid,
      useRelay: ref.read(settingsProvider).longDistance,
    );
    final partnerFirst = pairing.partner.name.split(' ').first;
    final sync = SyncEngine(
      link: link,
      handler: ref.read(audioHandlerProvider),
      // Read fresh each time, so a rescan is picked up.
      songById: (id) => ref.read(songsByIdProvider)[id],
      // Partner: play your own copy if you have the same song.
      findLocal: (title, artist, durationMs) => SyncEngine.matchSong(
        ref.read(songsProvider).value ?? const [],
        title,
        artist,
        durationMs,
      ),
    );
    // Host: songs the partner adds play next.
    sync.onAdded = (song) => _partnerAdded(song, partnerFirst);
    return TogetherSession(link, sync);
  }

  Future<void> _addsDone = Future.value();

  /// Host: put the partner's song in the queue (one at a time, in order).
  void _partnerAdded(SongAdded a, String who) {
    _addsDone = _addsDone.then((_) async {
      final handler = ref.read(audioHandlerProvider);
      try {
        final local = a.local;
        if (local != null) {
          await handler.addToQueue(
            local,
            addedBy: who,
            addedByUid: 'partner',
            next: true,
          );
        } else if (a.path != null) {
          await handler.addJamFile(
            path: a.path!,
            title: a.title,
            artist: a.artist,
            duration: a.duration,
            artUri: a.artUri,
            addedBy: who,
            addedByUid: 'partner',
            next: true,
          );
        } else {
          return;
        }
        SessionUi.toast?.call('$who added "${a.title}"');
      } catch (e) {
        debugPrint('Together: adding the partner\'s song failed: $e');
      }
    });
  }

  /// Partner: tapping a song (or Play / Shuffle on a list) offers to add it
  /// to the host's Up Next, instead of playing it here and drifting out of
  /// sync. Only once the host can take songs (else it plays as before).
  void _offerAdding(TogetherSession session) {
    final handler = ref.read(audioHandlerProvider);
    final host =
        (ref.read(pairingProvider).value?.partner.name ?? 'your partner')
            .split(' ')
            .first;
    bool intercept(
      List<Song> songs, {
      required bool whole,
      required bool shuffled,
    }) {
      if (state != session || !session.sync.canAdd) return false;
      unawaited(
        askAndAdd(
          songs: songs,
          whole: whole,
          shuffled: shuffled,
          host: host,
          where: 'Up Next',
          add: session.sync.addToHostQueue,
          stillHere: () => state == session,
        ),
      );
      return true; // never plays here, even if you say no
    }

    session._intercept = intercept;
    session._handler = handler;
    handler.interceptPlay = intercept;
  }

  /// Start a session and wait for the partner. If they are waiting for you
  /// already (they tapped first), join them instead: two phones both
  /// waiting would wait forever.
  Future<void> start() {
    _restarts = 2;
    final doc = ref.read(sessionDocProvider).value;
    final me = ref.read(authUserProvider).value?.uid;
    final created = doc?['createdAt'];
    final waiting =
        doc != null &&
        doc['host'] != me &&
        doc['offer'] != null &&
        doc['answer'] == null &&
        created is Timestamp &&
        DateTime.now().difference(created.toDate()) <
            const Duration(minutes: 10);
    if (waiting) debugPrint('Together: they are waiting already: joining');
    return _open(host: !waiting);
  }

  /// Join the session the partner started.
  Future<void> join() {
    _restarts = 2;
    return _open(host: false);
  }

  int _restarts = 0; // host: automatic new starts left
  int _turn = 0; // goes up with every start, join and leave

  /// Listens for what the connection itself can't solve.
  void _watch(TogetherSession session) {
    final link = session.link;
    DateTime? connectedAt;
    link.onPartnerLeft = () => unawaited(_partnerLeft(session));
    link.onNewSession = () {
      if (!identical(state, session)) return;
      // Playing your own music by now: don't take it away. (Try again joins.)
      final playing = ref.read(audioHandlerProvider).mediaItem.value;
      if (!link.isHost &&
          link.status.value == LinkStatus.failed &&
          playing != null &&
          playing.extras?['remote'] != true) {
        return;
      }
      unawaited(
        _open(host: false, again: true).catchError((Object e) {
          debugPrint('Together: joining their new session failed: $e');
        }),
      );
    };
    link.status.addListener(() {
      if (link.status.value == LinkStatus.connected) {
        connectedAt = DateTime.now();
      }
      if (link.status.value != LinkStatus.failed || !link.isHost) return;
      // The host lost the partner for good: open a new session by itself.
      // Their phone sees it and joins, also by itself. Not when the phones
      // never found each other (trying again wouldn't help).
      final since = connectedAt;
      if (since == null) return;
      if (DateTime.now().difference(since) > const Duration(seconds: 30)) {
        _restarts = 2;
      }
      if (_restarts <= 0) return;
      _restarts--;
      // A moment first: they may just have left (that's said separately).
      Future<void>.delayed(const Duration(seconds: 4), () async {
        bool stillLost() =>
            identical(state, session) && link.status.value == LinkStatus.failed;
        if (!stillLost() || !await _online(link.pairId, stillLost)) return;
        debugPrint('Together: lost the partner, starting again for them');
        try {
          await _open(host: true, again: true);
        } catch (e) {
          debugPrint('Together: starting again failed: $e');
        }
      });
    });
  }

  /// Waits until this phone really has internet again (a new session made
  /// without it couldn't be reached), for up to 5 minutes. false = no, or
  /// not needed any more.
  Future<bool> _online(String pairId, bool Function() needed) async {
    final doc = FirebaseFirestore.instance.collection('sessions').doc(pairId);
    final clock = Stopwatch()..start();
    while (clock.elapsed < const Duration(minutes: 5)) {
      try {
        await doc
            .get(const GetOptions(source: Source.server))
            .timeout(const Duration(seconds: 8));
        return needed();
      } catch (_) {
        await Future<void>.delayed(const Duration(seconds: 5));
      }
      if (!needed()) return false;
    }
    return false;
  }

  /// The partner tapped Leave: the session is over here too.
  Future<void> _partnerLeft(TogetherSession session) async {
    if (!identical(state, session)) return;
    debugPrint('Together: the partner left');
    final who = ref.read(pairingProvider).value?.partner.name.split(' ').first;
    _turn++;
    state = null;
    await session.close(); // (their phone removes it from Firestore)
    // A new session was started meanwhile: the music belongs to that one.
    if (state == null) await _giveMusicBack(session);
    SessionUi.toast?.call('${who ?? 'Your partner'} stopped listening');
  }

  Future<void> _open({required bool host, bool again = false}) async {
    // One shared-listening thing at a time.
    if (ref.read(jamProvider) != null) {
      throw StateError('Leave the Jam first');
    }
    if (state != null) {
      debugPrint(
        'Together: closing the old session to ${host ? 'start' : 'join'} again',
      );
    }
    final turn = ++_turn;
    final old = state;
    await old?.close();
    if (turn != _turn) return; // left, or started again, meanwhile
    final session = await _newSession();
    if (turn != _turn) return;
    if (session == null) {
      state = null;
      return;
    }
    session.again = again;
    // Coming back by itself: "can control playback" stays as you set it.
    if (again && host && old != null && old.link.isHost) {
      session.sync.partnerCanControl.value = old.sync.partnerCanControl.value;
    }
    _watch(session);
    state = session;
    ref.read(audioHandlerProvider).endSession = () async {
      if (state != null) await leave();
    };
    try {
      if (host) {
        // host() marks this phone as the host; then the engine starts and
        // sends the current song as soon as the partner connects.
        await session.link.host();
        if (!identical(state, session)) return;
        await session.sync.start();
        // Wakes their phone even if Ripple is closed. (Not when this phone
        // started again by itself: theirs joins by itself too.)
        if (!again) Push.sendInvite();
      } else {
        // The engine listens first, so not a single piece of the song
        // arriving right after connecting is missed.
        await session.sync.start();
        if (!identical(state, session)) return;
        _offerAdding(session);
        await session.link.join();
      }
    } catch (e) {
      if (!identical(state, session)) {
        // You tapped Leave (or started again) while this was still getting
        // going: it was stopped on purpose, nothing went wrong.
        debugPrint(
          'Together: ${host ? 'start' : 'join'} stopped: left meanwhile',
        );
        return;
      }
      debugPrint('Together: ${host ? 'start' : 'join'} failed: $e');
      await session.close();
      state = null;
      if (again) {
        // Nobody tapped anything, so say it, and don't leave their song on.
        await _giveMusicBack(session);
        SessionUi.toast?.call('The connection was lost');
      }
      rethrow;
    }
  }

  /// Leave and end the session for both phones.
  Future<void> leave() async {
    debugPrint('Together: Leave tapped');
    final session = state;
    session?.link.sayBye(); // first of all: Ripple may be closing
    _turn++;
    state = null;
    // Left before they joined: take back the invite on their phone.
    if (session != null &&
        session.link.isHost &&
        session.link.status.value != LinkStatus.connected) {
      Push.cancelInvite();
    }
    await session?.close(endSession: true);
    await _giveMusicBack(session);
  }

  Future<void> _giveMusicBack(TogetherSession? session) async {
    final handler = ref.read(audioHandlerProvider);
    if (session != null && session.link.isHost) {
      // The host keeps their queue, minus the songs the partner sent.
      final n = await handler.removeSentSongs();
      if (n > 0) debugPrint('Together: removed $n song(s) the partner sent');
    } else {
      // The partner gets their own music back.
      await handler.restoreOwnQueue(ref.read(songsByIdProvider));
    }
  }
}
