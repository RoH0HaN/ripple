import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../auth/auth_providers.dart';
import '../library/data/song.dart';
import '../library/library_providers.dart';
import '../player/player_providers.dart';
import 'data/jam_link.dart';
import 'data/jam_engine.dart';
import 'data/jam_start.dart';
import 'session_providers.dart';
import 'session_ui.dart';

/// Jam: one host plays music for up to 4 friends, all in sync.
///
/// It works like Listen Together, once per guest: the host keeps one
/// direct connection (and one sync engine) for each guest. Connections
/// never use the relay, so Jam costs nothing to run: they work on the same
/// Wi-Fi or hotspot, and over mobile data when the networks allow a direct
/// connection.
///
/// Firestore only introduces the phones:
///   jams/{CODE}                 host, hostName, hostPhoto, createdAt
///   jams/{CODE}/peers/{guestUid} name, photo; then offer / answer
///   …/peers/{guestUid}/hostCandidates, guestCandidates
const kJamMaxGuests = 4; // 5 phones in all, with the host

enum JamStatus { waiting, connecting, connected, failed, full, ended }

class JamException implements Exception {
  JamException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One guest, as the host sees them.
class JamGuest {
  JamGuest({
    required this.uid,
    required this.name,
    required this.photo,
    required this.link,
    required this.sync,
    this.knock,
  });

  /// When they knocked: a later one means they're trying again.
  final Object? knock;
  final String uid;
  final String name;
  final String? photo;
  final JamLink link;
  final JamEngine sync;
  bool get connected => link.status.value == LinkStatus.connected;
}

/// Someone in the Jam, for showing faces (host and guests alike).
typedef JamPerson = ({String name, String? photo, bool host});

class JamSession extends ChangeNotifier {
  JamSession._({
    required this.code,
    required this.isHost,
    required this.hostName,
    required this.hostPhoto,
  });

  final String code;
  final bool isHost;
  final String hostName;
  final String? hostPhoto;

  JamStatus get status => _status;
  JamStatus _status = JamStatus.waiting;

  /// Host: the guests, in the order they joined.
  List<JamGuest> get guests => List.unmodifiable(_guests);
  final _guests = <JamGuest>[];

  /// Everyone in the Jam (the host first), as the host last told us.
  List<JamPerson> get people => _people;
  List<JamPerson> _people = const [];

  /// Guest: the connection to the host.
  JamLink? link;
  JamEngine? sync;

  /// Host: starts each new song on every phone together.
  JamStart? start;

  final _subs = <StreamSubscription<dynamic>>[];
  bool _closed = false;

  /// Guest: this join is an automatic second try after the connection
  /// was lost ("Reconnecting…" rather than "Joining…").
  bool rejoining = false;
  bool _rejoinScheduled = false;
  DateTime? _connectedAt; // when the connection to the host came up

  /// Guest: connected, but out of touch for a moment.
  bool get reconnecting => link?.reconnecting.value ?? false;
  // guest: library taps → the Jam
  bool Function(
    List<Song> songs, {
    required bool whole,
    required bool shuffled,
  })?
  _intercept;

  void _set(JamStatus s) {
    if (_closed || _status == s) return;
    _status = s;
    notifyListeners();
  }

  void _changed() {
    if (!_closed) notifyListeners();
  }
}

final jamProvider = NotifierProvider<JamController, JamSession?>(
  JamController.new,
);

/// In someone else's Jam: the host's first name (they run the music, so
/// your playback controls are off). null = your controls work as usual.
final jamControlsLockedProvider = NotifierProvider<JamControlsLock, String?>(
  JamControlsLock.new,
);

class JamControlsLock extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? host) {
    if (state != host) state = host;
  }
}

class JamController extends Notifier<JamSession?> {
  FirebaseFirestore get _db => FirebaseFirestore.instance;

  @override
  JamSession? build() {
    ref.onDispose(() => _closeAll(state, endJam: true));
    return null;
  }

  // ================================================================ host

  /// Start a Jam and return its code.
  Future<String> start() async {
    final user = ref.read(authUserProvider).value;
    if (user == null) throw JamException('Sign in first');
    if (ref.read(togetherProvider) != null) {
      throw JamException('Leave Listen Together first');
    }
    await leave();

    final code = await _newCode();
    final jamDoc = _db.collection('jams').doc(code);
    await jamDoc.set({
      'host': user.uid,
      'hostName': user.displayName ?? 'Host',
      'hostPhoto': user.photoURL,
      'createdAt': FieldValue.serverTimestamp(),
    });

    // Songs guests sent last time: delete them, except one still in the
    // queue (the song that was playing when that Jam ended).
    final dir = Directory('${(await getTemporaryDirectory()).path}/jam_queue');
    try {
      await dir.create(recursive: true);
      final keep = {
        for (final p in ref.read(audioHandlerProvider).sentSongPaths())
          p.replaceAll(RegExp(r'\.[^./]+$'), ''),
      };
      await for (final f in dir.list()) {
        final base = f.path.replaceAll(RegExp(r'\.[^./]+$'), '');
        if (f is File && !keep.contains(base)) await f.delete();
      }
    } catch (_) {}

    final jam = JamSession._(
      code: code,
      isHost: true,
      hostName: user.displayName ?? 'You',
      hostPhoto: user.photoURL,
    );
    jam._set(JamStatus.connected); // the host is "in" right away
    jam._people = [(name: jam.hostName, photo: jam.hostPhoto, host: true)];
    jam.start = JamStart(
      ref.read(audioHandlerProvider),
      onChange: jam._changed,
    );
    state = jam;
    ref.read(audioHandlerProvider).endSession = () async {
      if (state != null) await leave();
    };

    // Guests knock by writing jams/{code}/peers/{their uid}.
    jam._subs.add(
      jamDoc.collection('peers').snapshots().listen((snap) {
        for (final change in snap.docChanges) {
          final uid = change.doc.id;
          final data = change.doc.data();
          if (change.type == DocumentChangeType.removed) {
            debugPrint('Jam: host drops $uid (their knock was removed)');
            unawaited(_dropGuest(jam, uid, endLink: false));
          } else if (data != null &&
              data['offer'] == null &&
              data['full'] != true) {
            final known = jam._guests.where((g) => g.uid == uid).firstOrNull;
            if (known == null) {
              unawaited(
                _acceptGuest(jam, user.uid, change.doc.reference, data, dir),
              );
            } else if (data['joinedAt'] != null &&
                data['joinedAt'] != known.knock) {
              // They lost touch and knock again, while they still count as
              // here (this phone was offline and never saw them go): let the
              // old connection go, or they'd be knocking forever.
              debugPrint('Jam: ${known.name} knocks again: letting them in');
              final knock = change.doc.reference;
              unawaited(
                _dropGuest(
                  jam,
                  uid,
                  endLink: false,
                ).then((_) => _acceptGuest(jam, user.uid, knock, data, dir)),
              );
            }
          }
        }
      }, onError: (Object e) => debugPrint('Jam: watching it failed: $e')),
    );
    return code;
  }

  Future<String> _newCode() async {
    const letters = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789'; // no 0/O, 1/I/L
    final rnd = Random.secure();
    for (var i = 0; i < 6; i++) {
      final code = List.generate(
        6,
        (_) => letters[rnd.nextInt(letters.length)],
      ).join();
      final existing = await _db.collection('jams').doc(code).get();
      if (!existing.exists) return code;
    }
    throw JamException('Couldn\'t start a Jam. Try again.');
  }

  Future<void> _acceptGuest(
    JamSession jam,
    String hostUid,
    DocumentReference<Map<String, dynamic>> doc,
    Map<String, dynamic> data,
    Directory dir,
  ) async {
    if (jam._closed) return;
    if (jam._guests.length >= kJamMaxGuests) {
      await doc.update({'full': true});
      return;
    }
    final uid = doc.id;
    final name = '${data['name'] ?? 'Guest'}';
    final link = JamLink(db: _db, myUid: hostUid, doc: doc, useRelay: false);
    final sync = _engine(
      link,
      jam: jam,
      queueDir: dir,
      guestName: name,
      guestUid: uid,
    );
    final guest = JamGuest(
      uid: uid,
      name: name,
      photo: data['photo'] as String?,
      link: link,
      sync: sync,
      knock: data['joinedAt'],
    );
    jam._guests.add(guest);
    _updatePeople(jam);

    void onStatus() {
      final s = link.status.value;
      if (s == LinkStatus.connected) {
        _updatePeople(jam);
        SessionUi.toast?.call('${name.split(' ').first} joined the Jam');
      } else if (s == LinkStatus.failed) {
        debugPrint('Jam: host drops $name (their connection failed)');
        unawaited(_dropGuest(jam, uid, endLink: true));
      }
      jam._changed();
    }

    link.status.addListener(onStatus);
    try {
      await link.host();
      await sync.start();
    } catch (e) {
      debugPrint('Jam: accepting $name failed: $e');
      await _dropGuest(jam, uid, endLink: true);
    }
  }

  /// A guest left, was removed, or their connection broke.
  Future<void> _dropGuest(
    JamSession jam,
    String uid, {
    required bool endLink,
  }) async {
    final i = jam._guests.indexWhere((g) => g.uid == uid);
    if (i < 0) return;
    final g = jam._guests.removeAt(i);
    final wasConnected = g.connected;
    await g.sync.dispose();
    await g.link.close(endSession: endLink);
    _updatePeople(jam);
    jam._changed();
    if (wasConnected && !jam._closed) {
      SessionUi.toast?.call('${g.name.split(' ').first} left the Jam');
    }
  }

  /// Host: remove someone from the Jam.
  Future<void> removeGuest(String uid) async {
    final jam = state;
    if (jam == null || !jam.isHost) return;
    final g = jam._guests.where((g) => g.uid == uid).firstOrNull;
    debugPrint('Jam: host removed ${g?.name ?? uid} (x tapped)');
    g?.link.sendJson({'t': 'end', 'removed': true});
    await _dropGuest(jam, uid, endLink: true);
  }

  /// Tell every guest who's here.
  void _updatePeople(JamSession jam) {
    jam._people = [
      (name: jam.hostName, photo: jam.hostPhoto, host: true),
      for (final g in jam._guests)
        if (g.connected) (name: g.name, photo: g.photo, host: false),
    ];
    final list = [
      for (final p in jam._people)
        {'name': p.name, 'photo': p.photo, 'host': p.host},
    ];
    for (final g in jam._guests) {
      g.link.sendJson({'t': 'people', 'list': list});
    }
    jam._changed();
  }

  /// A guest's song goes in the queue; everyone hears about it. One at a
  /// time: two guests adding at the same moment mustn't mix up the order.
  Future<void> _addsDone = Future.value();
  Future<void> _addToQueue(SongAdded a, String by, String byUid) =>
      _addsDone = _addsDone.then((_) async {
        try {
          await _addOne(a, by, byUid);
        } catch (e) {
          debugPrint('Jam: adding "${a.title}" failed: $e');
        }
      });

  Future<void> _addOne(SongAdded a, String by, String byUid) async {
    final handler = ref.read(audioHandlerProvider);
    if (a.local != null) {
      await handler.addToQueue(
        a.local!,
        addedBy: by,
        addedByUid: byUid,
        next: true,
      );
    } else if (a.path != null) {
      await handler.addJamFile(
        path: a.path!,
        title: a.title,
        artist: a.artist,
        duration: a.duration,
        artUri: a.artUri,
        addedBy: by,
        addedByUid: byUid,
        next: true,
      );
    }
    final first = by.split(' ').first;
    SessionUi.toast?.call('$first added "${a.title}"');
    final jam = state;
    if (jam == null) return;
    for (final g in jam._guests) {
      g.link.sendJson({'t': 'added', 'by': by, 'title': a.title});
    }
  }

  // =============================================================== guest

  /// Automatic rejoins left after a lost connection (reset by a real join).
  int _rejoinsLeft = 0;

  /// Join a Jam with its code.
  Future<void> join(String rawCode) {
    _rejoinsLeft = 2;
    return _join(rawCode, auto: false);
  }

  Future<void> _join(String rawCode, {required bool auto}) async {
    final user = ref.read(authUserProvider).value;
    if (user == null) throw JamException('Sign in first');
    if (ref.read(togetherProvider) != null) {
      throw JamException('Leave Listen Together first');
    }
    final code = rawCode.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (code.length != 6) {
      throw JamException('A Jam code has 6 letters and numbers');
    }
    await leave(restore: !auto); // knocking again: keep the session's song

    final jamDoc = _db.collection('jams').doc(code);
    final snap = await jamDoc.get();
    final data = snap.data();
    final created = (data?['createdAt'] as Timestamp?)?.toDate();
    if (data == null ||
        (created != null &&
            DateTime.now().difference(created) > const Duration(hours: 12))) {
      throw JamException('No Jam with that code. Check it and try again.');
    }
    if (data['host'] == user.uid) {
      throw JamException('That\'s your own Jam');
    }

    final jam = JamSession._(
      code: code,
      isHost: false,
      hostName: '${data['hostName'] ?? 'Host'}',
      hostPhoto: data['hostPhoto'] as String?,
    )..rejoining = auto;
    jam._people = [(name: jam.hostName, photo: jam.hostPhoto, host: true)];
    state = jam;
    ref.read(audioHandlerProvider).endSession = () async {
      if (state != null) await leave();
    };

    // Tapping a song in your library now offers to add it to the Jam.
    final handler = ref.read(audioHandlerProvider);
    bool intercept(
      List<Song> songs, {
      required bool whole,
      required bool shuffled,
    }) {
      if (state != jam || jam.status != JamStatus.connected) {
        return false;
      }
      unawaited(
        askAndAdd(
          songs: songs,
          whole: whole,
          shuffled: shuffled,
          host: jam.hostName.split(' ').first,
          where: 'the Jam',
          add: addSong,
          stillHere: () => state == jam,
        ),
      );
      return true; // never plays here, even if you say no
    }

    handler.interceptPlay = intercept;
    jam._intercept = intercept;
    jam.addListener(() => _syncLock(jam));
    _syncLock(jam);

    final me = jamDoc.collection('peers').doc(user.uid);
    // A fresh document each time (also clears an old offer from before).
    await me.set({
      'name': user.displayName ?? 'Guest',
      'photo': user.photoURL,
      'joinedAt': FieldValue.serverTimestamp(),
    });

    // Nobody opens the door: their Ripple isn't running any more. Don't
    // knock forever.
    Timer(const Duration(seconds: 40), () {
      if (jam._closed || state != jam || jam.status != JamStatus.waiting) {
        return;
      }
      debugPrint('Jam: no answer from the host, giving up');
      jam._set(JamStatus.failed);
    });

    var joining = false;
    jam._subs.add(
      me.snapshots().listen((s) async {
        if (jam._closed) return;
        final d = s.data();
        if (d == null) {
          // The host ends or removes us with an "end" message first. Gone
          // without one: their phone dropped us after losing touch. Knock
          // again, rather than saying the Jam ended.
          if (jam.status == JamStatus.connected ||
              jam.status == JamStatus.connecting) {
            _connectionLost(jam);
          } else if (jam.status != JamStatus.failed) {
            jam._set(JamStatus.ended);
          }
          return;
        }
        if (d['full'] == true) {
          jam._set(JamStatus.full);
          return;
        }
        if (d['offer'] != null && !joining) {
          joining = true;
          await _connect(jam, user.uid, me);
        }
      }, onError: (Object e) => debugPrint('Jam: watching it failed: $e')),
    );
  }

  Future<void> _connect(
    JamSession jam,
    String myUid,
    DocumentReference<Map<String, dynamic>> me,
  ) async {
    final link = JamLink(db: _db, myUid: myUid, doc: me, useRelay: false);
    final sync = _engine(link, jam: jam);
    jam.link = link;
    jam.sync = sync;
    link.reconnecting.addListener(jam._changed);
    link.status.addListener(() {
      switch (link.status.value) {
        case LinkStatus.connecting:
          jam._set(JamStatus.connecting);
        case LinkStatus.connected:
          jam.rejoining = false;
          jam._connectedAt = DateTime.now();
          jam._set(JamStatus.connected);
        case LinkStatus.failed:
          if (jam.status != JamStatus.ended) _connectionLost(jam);
        default:
          break;
      }
    });
    jam._set(JamStatus.connecting);
    try {
      // Listen first, so no piece of the first song is missed.
      await sync.start();
      await link.join();
    } catch (e) {
      debugPrint('Jam: joining failed: $e');
      _connectionLost(jam);
    }
  }

  /// The connection to the host is gone: knock again (twice), then give up
  /// with "Couldn't reach …" and a Try again button.
  void _connectionLost(JamSession jam) {
    if (state != jam || jam._closed || jam._rejoinScheduled) return;
    // Connected for a good while before this loss: two fresh tries. A
    // connection that drops right away doesn't earn them back (no loop).
    final since = jam._connectedAt;
    if (since != null &&
        DateTime.now().difference(since) > const Duration(seconds: 30)) {
      _rejoinsLeft = 2;
    }
    if (_rejoinsLeft <= 0) {
      jam._set(JamStatus.failed);
      return;
    }
    _rejoinsLeft--;
    jam._rejoinScheduled = true;
    jam.rejoining = true;
    jam._set(JamStatus.connecting);
    final code = jam.code;
    debugPrint(
      'Jam: lost the host, knocking again ($_rejoinsLeft left after this)',
    );
    Future<void>.delayed(const Duration(seconds: 2), () async {
      if (state != jam) return; // left, or joined something else meanwhile
      try {
        await _join(code, auto: true);
      } catch (e) {
        // The Jam itself is gone (ended while we were away).
        SessionUi.toast?.call(
          e is JamException ? e.message : 'Couldn\'t rejoin the Jam',
        );
      }
    });
  }

  /// Guests can't use the playback controls or change the queue.
  void _syncLock(JamSession jam) {
    final locked =
        state == jam &&
        !jam.isHost &&
        (jam.status == JamStatus.waiting ||
            jam.status == JamStatus.connecting ||
            jam.status == JamStatus.connected);
    ref
        .read(jamControlsLockedProvider.notifier)
        .set(locked ? jam.hostName.split(' ').first : null);
  }

  /// Guest: put one of your songs in the Jam's queue.
  Future<bool> addSong(Song song) async {
    final jam = state;
    final sync = jam?.sync;
    if (jam == null ||
        jam.isHost ||
        sync == null ||
        jam.status != JamStatus.connected) {
      return false;
    }
    return sync.addToHostQueue(song);
  }

  // ================================================================ both

  JamEngine _engine(
    JamLink link, {
    required JamSession jam,
    Directory? queueDir,
    String? guestName,
    String? guestUid,
  }) {
    return JamEngine(
      link: link,
      handler: ref.read(audioHandlerProvider),
      jam: true,
      songById: (id) => ref.read(songsByIdProvider)[id],
      findLocal: (title, artist, durationMs) => JamEngine.matchSong(
        ref.read(songsProvider).value ?? const [],
        title,
        artist,
        durationMs,
      ),
      peerUid: guestUid,
      addedDir: queueDir,
      starter: jam.start,
      onAdded: guestName == null
          ? null
          : (a) => _addToQueue(a, guestName, guestUid ?? ''),
      onOther: (m) => _onMessage(jam, m),
    );
  }

  void _onMessage(JamSession jam, Map<String, dynamic> m) {
    switch (m['t']) {
      case 'people':
        final list = m['list'];
        if (list is List) {
          jam._people = [
            for (final p in list.whereType<Map>())
              (
                name: '${p['name'] ?? ''}',
                photo: p['photo'] as String?,
                host: p['host'] == true,
              ),
          ];
          jam._changed();
        }
      case 'added':
        final me = ref.read(authUserProvider).value?.displayName;
        final by = '${m['by'] ?? ''}';
        SessionUi.toast?.call(
          by == me
              ? 'Added "${m['title']}" to the Jam'
              : '${by.split(' ').first} added "${m['title']}"',
        );
      case 'end':
        if (!jam.isHost) {
          debugPrint(
            'Jam: the host said the Jam ended (removed: ${m['removed']})',
          );
          SessionUi.toast?.call(
            m['removed'] == true
                ? 'You were removed from the Jam'
                : 'The Jam has ended',
          );
          jam._set(JamStatus.ended);
          unawaited(leave());
        }
    }
  }

  /// Leave the Jam (guest), or end it for everyone (host). A guest gets
  /// their own music back ([restore]; not when knocking again).
  Future<void> leave({bool restore = true}) async {
    final jam = state;
    if (jam != null && !jam._closed) {
      debugPrint(jam.isHost ? 'Jam: ending the Jam' : 'Jam: leaving the Jam');
    }
    state = null;
    ref.read(jamControlsLockedProvider.notifier).set(null);
    await _closeAll(jam, endJam: true);
    if (jam != null && jam.isHost) {
      // The host keeps their queue, minus the songs guests sent.
      final n = await ref.read(audioHandlerProvider).removeSentSongs();
      if (n > 0) debugPrint('Jam: removed $n song(s) guests sent');
    } else if (restore) {
      await ref
          .read(audioHandlerProvider)
          .restoreOwnQueue(ref.read(songsByIdProvider));
    }
  }

  Future<void> _closeAll(JamSession? jam, {required bool endJam}) async {
    if (jam == null || jam._closed) return;
    jam._closed = true;
    for (final s in jam._subs) {
      await s.cancel();
    }
    jam._subs.clear();
    if (jam.isHost) {
      for (final g in [...jam._guests]) {
        g.link.sendJson({'t': 'end'});
      }
      for (final g in [...jam._guests]) {
        await g.sync.dispose();
        await g.link.close(endSession: true);
      }
      jam._guests.clear();
      jam.start?.dispose();
      jam.start = null;
      if (endJam) {
        try {
          // Guests who never connected: clear their knock too.
          final peers = await _db
              .collection('jams')
              .doc(jam.code)
              .collection('peers')
              .get();
          for (final p in peers.docs) {
            await p.reference.delete();
          }
          await _db.collection('jams').doc(jam.code).delete();
        } catch (_) {}
      }
    } else {
      final handler = ref.read(audioHandlerProvider);
      if (handler.interceptPlay == jam._intercept) {
        handler.interceptPlay = null;
      }
      await jam.sync?.dispose();
      // Also removes our knock and the network details from Firestore.
      await jam.link?.close(endSession: true);
      if (jam.link == null) {
        try {
          final user = ref.read(authUserProvider).value;
          if (user != null) {
            await _db
                .collection('jams')
                .doc(jam.code)
                .collection('peers')
                .doc(user.uid)
                .delete();
          }
        } catch (_) {}
      }
    }
    jam.dispose();
  }
}
