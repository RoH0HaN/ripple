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
  return FirebaseFirestore.instance
      .collection('sessions')
      .doc(pairing.id)
      .snapshots()
      .map((s) => s.data());
});

/// A running Listen Together session on this phone:
/// the connection + the engine that shares and syncs the music.
class TogetherSession {
  TogetherSession(this.link, this.sync);
  final PeerLink link;
  final SyncEngine sync;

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

  /// Start a session and wait for the partner.
  Future<void> start() => _open(host: true);

  /// Join the session the partner started.
  Future<void> join() => _open(host: false);

  Future<void> _open({required bool host}) async {
    // One shared-listening thing at a time.
    if (ref.read(jamProvider) != null) {
      throw StateError('Leave the Jam first');
    }
    if (state != null) {
      debugPrint(
        'Together: closing the old session to ${host ? 'start' : 'join'} again',
      );
    }
    await state?.close();
    state = null;
    final session = await _newSession();
    if (session == null) return;
    state = session;
    try {
      if (host) {
        // host() marks this phone as the host; then the engine starts and
        // sends the current song as soon as the partner connects.
        await session.link.host();
        await session.sync.start();
        Push.sendInvite(); // wakes their phone even if Ripple is closed
      } else {
        // The engine listens first, so not a single piece of the song
        // arriving right after connecting is missed.
        await session.sync.start();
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
      rethrow;
    }
  }

  /// Leave and end the session for both phones.
  Future<void> leave() async {
    debugPrint('Together: Leave tapped');
    final session = state;
    state = null;
    // Left before they joined: take back the invite on their phone.
    if (session != null &&
        session.link.isHost &&
        session.link.status.value != LinkStatus.connected) {
      Push.cancelInvite();
    }
    await session?.close(endSession: true);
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
