import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' show LoopMode;
import 'package:path_provider/path_provider.dart';

import '../../library/data/artwork_source.dart';
import '../../library/data/song.dart';
import '../../player/audio_handler.dart';
import '../../player/true_position.dart';
import 'fine_sync.dart';
import 'jam_link.dart';
import 'jam_start.dart';
import 'shared_queue.dart';

export 'shared_queue.dart';

/// Jam, the music part (one engine per guest on the host). A copy of
/// Listen Together's engine with Jam's extras; kept apart on purpose.
///
/// HOST (the phone that started): whenever a song starts playing, it tells
/// the partner which song it is. If the partner already has that song in
/// their own library, they play their copy and nothing is sent; otherwise
/// the file is sent in 32 KB pieces. Every few seconds, and on every
/// play / pause / seek, the host says "I'm at 1:42, playing, at time T".
/// It also shares its Up Next ("queue"), and once the current song is on the
/// partner's phone it sends the NEXT song early ("pre"), so the change of
/// song needs no download.
///
/// PARTNER: saves the pieces to a temporary file, plays it, and uses the
/// shared clock (from PeerLink's pings) to work out where the host is RIGHT
/// NOW. Small drift is fixed by playing 1–4 % faster or slower for a few
/// seconds (you can't hear that); only a big jump (> 0.8 s) is fixed with
/// a seek.
///
/// In a Jam, the host has one engine (and one connection) per guest.
class JamEngine implements SharedQueueSource {
  JamEngine({
    required this.link,
    required this.handler,
    required this.songById,
    required this.findLocal,
    this.jam = false,
    this.peerUid,
    this.onOther,
    this.onAdded,
    this.addedDir,
    this.starter,
  }) : partnerCanControl = ValueNotifier<bool>(!jam);

  /// Jam host: starts each new song on every phone together (shared by all
  /// the guests' engines).
  final JamStart? starter;

  /// Log line with the time, so the phones' logs can be lined up.
  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Jam $t: $text');
  }

  static String _mb(Object? bytes) =>
      '${(((bytes as num?) ?? 0) / 1048576).toStringAsFixed(1)} MB';

  final JamLink link;
  final RippleAudioHandler handler;
  final Song? Function(int id) songById;

  /// Partner: the same song in your own library, if you have it.
  final Song? Function(String title, String artist, int durationMs) findLocal;

  /// Jam: guests can't play / pause / skip (their buttons do nothing). They
  /// can add songs, and remove the ones they added.
  final bool jam;

  /// Host: the account on the other end (who "added by" belongs to).
  final String? peerUid;

  /// Messages the engine doesn't handle itself (Jam: people, end…).
  final void Function(Map<String, dynamic> message)? onOther;

  /// Host: a song the other phone added is ready for the queue.
  final void Function(SongAdded added)? onAdded;

  /// Host: where songs sent by the other phone are saved.
  final Directory? addedDir;

  /// What this version of Ripple understands (sent in "hello").
  /// 3 = shared queue, queue commands, songs sent early.
  /// 4 = "got" (how much of a song really arrived) and "resend".
  static const protocol = 4;

  /// Same song? Same title and artist (ignoring case, spaces and
  /// punctuation) and the same length within 2 s. A different format or
  /// bitrate of the same song is fine: syncing goes by position.
  static Song? matchSong(
    List<Song> songs,
    String title,
    String artist,
    int durationMs,
  ) {
    String norm(String s) =>
        s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');
    final t = norm(title), a = norm(artist);
    if (t.isEmpty) return null;
    for (final s in songs) {
      if (norm(s.title) == t &&
          norm(s.artist) == a &&
          (s.duration.inMilliseconds - durationMs).abs() <= 2000) {
        return s;
      }
    }
    return null;
  }

  /// 0..1 while the current song is being sent (host) or received (partner).
  final transfer = ValueNotifier<double?>(null);

  /// How far the partner's phone is from the host, in ms (+ = ahead).
  final gapMs = ValueNotifier<int?>(null);

  /// The song you're both hearing (null until the partner has it).
  final sharedTitle = ValueNotifier<String?>(null);

  /// Host: whether the partner may control playback and the queue.
  /// Partner: what the host has allowed. (Jam: never.)
  @override
  final ValueNotifier<bool> partnerCanControl;

  /// Partner: the host's Up Next (null until it arrives).
  @override
  final remoteQueue = ValueNotifier<SharedQueue?>(null);

  /// Partner: small covers for [remoteQueue], by song key.
  @override
  final remoteArt = <String, Uint8List>{};

  static const _chunk = 32 * 1024;
  static const _startLeadMs = 150; // seeking + starting takes about this long

  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _heartbeat;
  bool _disposed = false;
  late final Directory _dir;

  Future<void> start() async {
    _dir = Directory('${(await getTemporaryDirectory()).path}/together');
    await _dir.create(recursive: true);
    if (!link.isHost) await _deleteFiles(); // leftovers from an earlier session
    await addedDir?.create(recursive: true);

    link.onJson = _onJson;
    link.onBinary = _onBinary;
    link.status.addListener(_onStatus);
    if (link.isHost) {
      _startHost();
    } else {
      // Her buttons (app, notification, headphones) go to the host.
      handler.remote = _forwardToHost;
      handler.stoppedHere.addListener(_onStoppedHere);
      _watchdog = Timer.periodic(const Duration(seconds: 5), (_) => _watch());
      // Your own Loop would replay the shared song at its end: off while
      // in the Jam (put back when you leave).
      _ownLoop = handler.player.loopMode;
      await handler.player.setLoopMode(LoopMode.off);
    }
  }

  LoopMode? _ownLoop; // guest: your Loop setting, put back on leaving

  void _onStatus() {
    if (!link.isHost && link.status.value == LinkStatus.failed) {
      // Lost for good: the song plays on, with this phone's own buttons.
      if (handler.remote == _forwardToHost) handler.remote = null;
      unawaited(_setSpeed(1.0));
    }
    if (link.status.value != LinkStatus.connected) return;
    if (!link.isHost) handler.remote = _forwardToHost;
    if (link.isHost) {
      // Connected after a song was already playing: send that one now.
      link.sendJson({'t': 'control', 'on': partnerCanControl.value});
      // (They join where everyone is: nothing is held for this one.)
      if (_sentKey == null) {
        _hostSongChanged(handler.mediaItem.value, initial: true);
      }
    } else {
      _sayHello();
    }
  }

  /// Guest: tell the host which Ripple this is. The host only sends the
  /// queue (and songs early) after it, so if no queue has come back, say it
  /// again (a message sent the moment the lane opens can be missed).
  Timer? _helloTimer;
  void _sayHello([int attempt = 1]) {
    _helloTimer?.cancel();
    if (_disposed || !link.isOpen || remoteQueue.value != null) return;
    debugPrint('Jam: hello to the host (try $attempt)');
    link.sendJson({'t': 'hello', 'v': protocol});
    if (attempt >= 5) return;
    _helloTimer = Timer(
      Duration(seconds: 2 * attempt),
      () => _sayHello(attempt + 1),
    );
  }

  /// Partner: send a button press to the host. false = not sent, so the
  /// handler does it locally (not connected yet, or not allowed).
  bool _forwardToHost(String action, Duration? position) {
    // The connection is gone for good: this phone's own buttons again.
    if (link.status.value != LinkStatus.connected) return false;
    // Jam guest: the host runs the music; buttons here do nothing.
    if (jam) return link.isOpen && _loadedKey != null;
    if (!link.isOpen || !partnerCanControl.value || _loadedKey == null) {
      return false;
    }
    link.sendJson({
      't': 'cmd',
      'a': action,
      if (position != null) 'pos': position.inMilliseconds,
    });
    return true;
  }

  /// Host: the switch "She can control playback" (and the queue).
  void setPartnerCanControl(bool on) {
    partnerCanControl.value = on;
    link.sendJson({'t': 'control', 'on': on});
  }

  // ======================================================== sending files

  /// Only one file goes over the connection at a time. Its pieces must never
  /// mix with another file's: the other phone writes them all to whichever
  /// file it has open.
  Future<void> _txChain = Future.value();

  Future<void> _exclusive(Future<void> Function() job) {
    final done = Completer<void>();
    _txChain = _txChain.then((_) async {
      try {
        await job();
      } catch (e) {
        debugPrint('Jam: send failed: $e');
      } finally {
        done.complete();
      }
    });
    return done.future;
  }

  /// Sends [path] in pieces while [keepGoing] stays true. false = stopped.
  Future<bool> _sendPieces(
    String path,
    bool Function() keepGoing, {
    ValueNotifier<double?>? progress,
    void Function(double sent)? onProgress,
    int maxQueued = 256 * 1024,
  }) async {
    final file = File(path);
    final size = await file.length();
    final raf = await file.open();
    try {
      var sent = 0;
      while (sent < size) {
        if (!keepGoing() || _disposed) return false;
        final bytes = await raf.read(_chunk);
        if (bytes.isEmpty) break;
        if (!await link.sendBinary(bytes, maxQueued: maxQueued)) {
          return false;
        }
        sent += bytes.length;
        if (progress != null) progress.value = sent / size;
        if (size > 0) onProgress?.call(sent / size);
      }
      return true;
    } finally {
      await raf.close();
    }
  }

  /// What the other phone needs to know about a song before its pieces.
  Future<Map<String, Object?>?> _describe(MediaItem item, String key) async {
    final id = item.extras?['songId'] as int?;
    final song = id == null ? null : songById(id);
    final jamPath = item.extras?['jamPath'] as String?;
    final path = song?.path ?? jamPath;
    if (path == null) return null;
    final size = await File(path).length();
    Uint8List? art;
    if (song != null) {
      art = await ArtworkSource.load(song.id, 512);
    } else if (item.artUri?.scheme == 'file') {
      try {
        art = await File.fromUri(item.artUri!).readAsBytes();
      } catch (_) {}
    }
    final dot = path.lastIndexOf('.');
    final ext = dot < 0 ? 'audio' : path.substring(dot + 1).toLowerCase();
    final lyrics = song == null ? null : await _readLyricsFile(path);
    return {
      'key': key,
      'path': path, // removed before sending
      'title': song?.title ?? item.title,
      'artist': song?.artist ?? item.artist ?? '',
      'dur': (song?.duration ?? item.duration ?? Duration.zero).inMilliseconds,
      'size': size,
      'ext': ext,
      // Small cover for her notification / lock screen.
      if (art != null && art.length < 80000) 'art': base64Encode(art),
      // The .ttml / .lrc next to the song, so her lyrics match yours.
      if (lyrics != null) 'lyrics': lyrics.text,
      if (lyrics != null) 'lyricsExt': lyrics.ext,
      // v2: wait for "have" / "need" before sending the file.
      'v': 2,
    };
  }

  // ================================================================ HOST

  String? _sentKey; // the song on (or going to) the partner's phone
  bool _partnerReady = false;
  int _sendGen = 0; // bumps when a newer song starts, to stop an old send
  Completer<bool>? _answer; // partner: "have it" (true) or "send it" (false)
  int _peerProtocol = 0; // from "hello"; 0 = an older Ripple

  Timer? _songSettle;

  void _startHost() {
    // BehaviorSubject: fires right away with the current song too. Waits a
    // moment for the song to settle: starting a new list passes through
    // other songs for a few milliseconds, and those mustn't be sent.
    _subs.add(
      handler.mediaItem.listen((_) {
        _songSettle?.cancel();
        _songSettle = Timer(
          const Duration(milliseconds: 250),
          () => _hostSongChanged(handler.mediaItem.value),
        );
      }),
    );
    _subs.add(handler.player.playingStream.listen((_) => _sendState()));
    _subs.add(
      handler.player.positionDiscontinuityStream.listen((_) => _sendState()),
    );
    // The queue changed (added, removed, moved, shuffled, next song…).
    _subs.add(handler.queue.listen((_) => _queueChanged()));
    _subs.add(handler.player.currentIndexStream.listen((_) => _queueChanged()));
    _subs.add(
      handler.player.shuffleModeEnabledStream.listen((_) => _queueChanged()),
    );
    _subs.add(
      handler.player.sequenceStateStream.listen((_) => _queueChanged()),
    );
    _heartbeat = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _sendState(),
    );
  }

  /// The key of the song this item plays: a library id, or for a song a
  /// partner / guest sent, its file.
  static String? keyOf(MediaItem? item) {
    final id = item?.extras?['songId'];
    if (id is int) return '$id';
    final path = item?.extras?['jamPath'];
    if (path is String) return 'j${path.hashCode.toUnsigned(32)}';
    return null;
  }

  /// [initial]: the song already playing when this guest connected.
  Future<void> _hostSongChanged(MediaItem? item, {bool initial = false}) async {
    if (item == null || !link.isOpen || _disposed) return;
    final key = keyOf(item);
    if (key == null || key == _sentKey) return;

    _log('host now playing "${item.title}"');
    _sentKey = key;
    _partnerReady = false;
    sharedTitle.value = null;
    final gen = ++_sendGen;
    // An older song still waiting for this guest's "have / need" answer:
    // stop waiting now, so this song isn't held up behind it.
    final old = _answer;
    if (old != null && !old.isCompleted) old.complete(false);
    if (key == _preKey) {
      // This very song was sent early (or is on its way): let that finish;
      // they play that copy as soon as it's complete.
      _reuseKey = key;
      _log('"${item.title}" was sent early: using that');
    } else {
      // A different song on its way early: stop it; this one goes first.
      _reuseKey = null;
      _preGen++;
      final pre = _preAnswer;
      if (pre != null && !pre.isCompleted) pre.complete(false);
    }
    _preKey = null;
    if (!initial) {
      // Everyone starts it together: wait for this guest too. Not while
      // they're out of touch, that could take long: they join in later.
      if (link.reconnecting.value) {
        starter?.gone(this);
      } else {
        starter?.waitFor(this, key, () => transfer.value ?? 0);
      }
      // Tell them at once, so their old song stops now: the song itself
      // may wait its turn behind a file on its way.
      link.sendJson({'t': 'wait', 'key': key});
    }

    await _exclusive(() async {
      if (gen != _sendGen || _disposed) return;
      final meta = await _describe(item, key);
      if (meta == null || gen != _sendGen) return;
      final path = meta.remove('path') as String;

      link.sendJson({'t': 'song', ...meta}, files: true);
      // Does the partner already have it (in their library, or sent early)?
      // (An older Ripple doesn't answer: after 5 s we just send the file.)
      final answer = _answer = Completer<bool>();
      final has = await answer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () => false,
      );
      if (gen != _sendGen || _disposed) return;
      if (has) {
        debugPrint('Jam: partner has "${meta['title']}", not sending it');
        return; // they play their own copy and say "ready"
      }
      transfer.value = 0;
      _log('sending "${meta['title']}" (${_mb(meta['size'])})');
      final clock = Stopwatch()..start();
      // A newer partner reports what really arrived ("got"); with an
      // older one, show what's been handed to the connection.
      final done = await _sendPieces(
        path,
        () => gen == _sendGen,
        progress: _peerProtocol >= 4 ? null : transfer,
      );
      if (!done || gen != _sendGen) return;
      link.sendJson({'t': 'eof', 'key': key}, files: true);
      _log('sent "${meta['title']}" in ${clock.elapsed.inSeconds} s');
    });
  }

  /// The .ttml (preferred) or .lrc next to the song, if it's small.
  /// Needs "All files access"; without it this just finds nothing and her
  /// phone looks the song up on LRCLIB instead.
  static Future<({String text, String ext})?> _readLyricsFile(
    String songPath,
  ) async {
    final base = songPath.replaceAll(RegExp(r'\.[^./]+$'), '');
    for (final ext in const ['ttml', 'lrc']) {
      try {
        final f = File('$base.$ext');
        if (await f.exists() && await f.length() < 60000) {
          return (text: await f.readAsString(), ext: ext);
        }
      } catch (_) {}
    }
    return null;
  }

  /// "I'm at this position, playing (or not), at this moment."
  Future<void> _sendState() async {
    if (_disposed || !link.isOpen || !_partnerReady || _sentKey == null) {
      return;
    }
    if (keyOf(handler.mediaItem.value) != _sentKey) {
      return; // still sending the next song
    }
    final p = handler.player;
    final key = _sentKey;
    final here = await TruePosition.of(p);
    // (The song changed while asking: this isn't about it any more.)
    if (_disposed || !link.isOpen || key != _sentKey || !_partnerReady) return;
    link.sendJson({
      't': 'state',
      'key': _sentKey,
      'pos': here.pos,
      'playing': p.playing,
      'at': here.at,
    });
  }

  // ------------------------------------------- host: the next song, early

  String? _preKey; // the next song, being sent (or sent) early
  Completer<bool>? _preAnswer;
  int _preGen = 0; // a song change to a DIFFERENT song stops an early send
  String? _reuseKey; // became the song now while being sent early

  /// Once the current song is on the partner's phone, send the next one.
  void _maybeSendNext() {
    if (_disposed || !link.isOpen || _peerProtocol < 3 || !_partnerReady) {
      return;
    }
    final next = handler.upNext().firstOrNull?.item;
    final key = keyOf(next);
    if (next == null || key == null || key == _sentKey || key == _preKey) {
      return;
    }
    _preKey = key; // a send of an older "next" sees this and stops
    final pg = _preGen;

    unawaited(
      _exclusive(() async {
        bool current() =>
            pg == _preGen && (_preKey == key || _reuseKey == key) && !_disposed;
        if (!current()) return;
        final meta = await _describe(next, key);
        if (meta == null || !current()) return;
        final path = meta.remove('path') as String;

        link.sendJson({'t': 'pre', ...meta}, files: true);
        final answer = _preAnswer = Completer<bool>();
        // No answer: they can't take songs early after all. Don't send.
        final has = await answer.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () => true,
        );
        if (has) {
          _log('guest has the next song "${meta['title']}" already');
          return;
        }
        if (!current()) return;
        _log(
          'sending the next song "${meta['title']}" early (${_mb(meta['size'])})',
        );
        final clock = Stopwatch()..start();
        // A small backlog: the next song yields to play / pause / sync.
        final done = await _sendPieces(
          path,
          current,
          maxQueued: 128 * 1024,
          // Became the song now on its way: show how far it is.
          onProgress: (p) {
            if (_reuseKey == key) transfer.value = p;
          },
        );
        _log(
          done && current()
              ? 'sent the next song "${meta['title']}" early in ${clock.elapsed.inSeconds} s'
              : 'stopped sending "${meta['title']}" early (the next song changed)',
        );
        // Stopped half way (the song changed, or a different song is next
        // now): tell them to throw the half file away. Still inside the
        // lock, so it arrives before any other file's pieces.
        link.sendJson({
          't': done && current() ? 'preEof' : 'preAbort',
          'key': key,
        }, files: true);
        if (!done && _preKey == key) _preKey = null;
      }),
    );
  }

  // ------------------------------------------------- host: shared queue

  Timer? _queueTimer;
  bool _queueSending = false;
  bool _queueAgain = false;
  final _artSent = <String>{};
  String? _lastQueue; // the last copy sent

  /// Covers for the shared queue, by song key (shared by every engine).
  static final _artCache = <String, String?>{};

  void _queueChanged() {
    if (_disposed || !link.isHost) return;
    _queueTimer?.cancel();
    _queueTimer = Timer(const Duration(milliseconds: 300), () {
      unawaited(_sendQueue());
      _maybeSendNext();
    });
  }

  Future<void> _sendQueue() async {
    if (_disposed || !link.isOpen || _peerProtocol < 3) return;
    if (_queueSending) {
      _queueAgain = true;
      return;
    }
    _queueSending = true;
    try {
      do {
        _queueAgain = false;
        // WebRTC closes the whole lane if one message is too big (over
        // 256 KB), so the list goes without covers, and each cover follows
        // in its own small message.
        final entries = handler.upNext().take(50).toList();
        final items = <Map<String, Object?>>[];
        final needArt = <MediaItem>[];
        for (final e in entries) {
          final key = keyOf(e.item);
          if (key == null) continue;
          if (!_artSent.contains(key)) needArt.add(e.item);
          items.add({
            'i': e.index,
            'k': key,
            'title': e.item.title,
            'artist': e.item.artist ?? '',
            'dur': _saneMs(e.item.duration),
            if (e.item.extras?['addedBy'] is String)
              'by': e.item.extras!['addedBy'],
            if (e.item.extras?['addedByUid'] is String)
              'byUid': e.item.extras!['addedByUid'],
          });
        }
        if (_disposed || !link.isOpen) return;
        final message = {
          't': 'queue',
          'items': items,
          'shuffle': handler.player.shuffleModeEnabled,
        };
        // Nothing changed since the last copy: don't send it again.
        final text = jsonEncode(message);
        if (text != _lastQueue) {
          _lastQueue = text;
          debugPrint('Jam: queue sent (${items.length} songs)');
          link.sendJson(message);
        }
        for (final item in needArt) {
          final key = keyOf(item);
          if (key == null || _artSent.contains(key)) continue;
          _artSent.add(key);
          final art = await _smallArt(item, key);
          if (_disposed || !link.isOpen) return;
          if (art != null) link.sendJson({'t': 'art', 'k': key, 'b': art});
        }
      } while (_queueAgain);
    } catch (e) {
      debugPrint('Jam: sending the queue failed: $e');
    } finally {
      _queueSending = false;
    }
  }

  /// A song's length, or 0 if the file reports nonsense (some voice notes
  /// claim to be years long).
  static int _saneMs(Duration? d) {
    final ms = d?.inMilliseconds ?? 0;
    return ms > 0 && ms < 12 * 3600 * 1000 ? ms : 0;
  }

  static Future<String?> _smallArt(MediaItem item, String key) async {
    if (_artCache.containsKey(key)) return _artCache[key];
    String? b64;
    try {
      final id = item.extras?['songId'] as int?;
      Uint8List? bytes;
      if (id != null) {
        bytes = await ArtworkSource.load(id, 128);
      } else if (item.artUri?.scheme == 'file') {
        bytes = await File.fromUri(item.artUri!).readAsBytes();
      }
      if (bytes != null && bytes.length < 40000) {
        b64 = base64Encode(bytes);
      }
    } catch (_) {}
    if (_artCache.length > 300) _artCache.clear();
    return _artCache[key] = b64;
  }

  /// The partner / guest asked to change the queue. Checked here: the
  /// queue may have changed since their copy, and they may not be allowed.
  void _runQueueCommand(Map<String, dynamic> m) {
    final items = handler.queue.value;
    final i = (m['i'] as num?)?.toInt();
    final action = m['a'];
    if (i == null || i < 0 || i >= items.length || keyOf(items[i]) != m['k']) {
      unawaited(_sendQueue()); // their copy is old: send a fresh one
      return;
    }
    final mine = peerUid != null && items[i].extras?['addedByUid'] == peerUid;
    final allowed = jam
        ? (action == 'remove' && mine)
        : partnerCanControl.value;
    if (!allowed) {
      unawaited(_sendQueue());
      return;
    }
    switch (action) {
      case 'remove':
        if (i != handler.player.currentIndex) {
          handler.removeFromQueue(i);
        }
      case 'move':
        final to = (m['to'] as num?)?.toInt();
        if (to != null &&
            to >= 0 &&
            to < items.length &&
            !handler.player.shuffleModeEnabled) {
          handler.moveInQueue(i, to);
        }
      case 'jump':
        handler.skipToQueueItem(i);
        handler.play();
    }
  }

  // ============================================================= PARTNER

  IOSink? _sink;
  String? _rxKey;
  String? _rxPath;
  Map<String, dynamic>? _rxMeta;
  int _rxSize = 0;
  int _rxGot = 0;
  int _rxReported = 0;

  // Download watchdog: no new piece for 20 s (while connected) → ask again.
  Timer? _watchdog;
  int _watchedGot = -1;
  int _stallSeconds = 0;

  void _watch() {
    if (_disposed || link.isHost) return;
    final waiting = _sink != null && link.isOpen && !link.reconnecting.value;
    if (!waiting) {
      _stallSeconds = 0;
      _watchedGot = -1;
      return;
    }
    if (_rxGot != _watchedGot) {
      _watchedGot = _rxGot;
      _stallSeconds = 0;
      return;
    }
    _stallSeconds += 5;
    if (_stallSeconds >= 20) {
      _stallSeconds = 0;
      debugPrint('Jam: the song stopped arriving, asking again');
      link.sendJson({'t': 'resend', 'key': _rxKey});
    }
  }

  String? _loadedKey;
  String? _loadedPath;
  DateTime _lastSyncLog = DateTime(0);
  Stopwatch? _rxClock; // guest: how long the current song took

  // The next song, arriving early.
  IOSink? _preSink;
  Future<void>? _preWritten; // the early copy, finished writing
  String? _preRxKey;
  String? _preRxPath;
  Map<String, dynamic>? _preRxMeta;
  ({String key, String path, Map<String, dynamic> meta})? _preReady;

  void _onJson(Map<String, dynamic> m) {
    switch (m['t']) {
      // partner side
      case 'song':
        if (!link.isHost) _rxStart(m);
      case 'eof':
        if (!link.isHost) _rxDone(m['key'] as String?);
      case 'state':
        if (!link.isHost) _applyState(m);
      case 'pre':
        if (!link.isHost) _preStart(m);
      case 'preEof':
        if (!link.isHost) unawaited(_preDone(m['key'] as String?));
      case 'preAbort':
        if (!link.isHost) unawaited(_preDrop());
      case 'queue':
        if (!link.isHost) _onQueue(m);
      case 'art':
        if (!link.isHost) _onArt(m);
      // host side
      case 'hello':
        if (link.isHost) {
          debugPrint('Jam: the guest said hello (v${m['v']})');
          _peerProtocol = (m['v'] as num?)?.toInt() ?? 0;
          _artSent.clear();
          _lastQueue = null; // a (new) guest: send it even if unchanged
          unawaited(_sendQueue());
          _maybeSendNext();
        }
      case 'ready':
        if (link.isHost && m['key'] == _sentKey) {
          _partnerReady = true;
          transfer.value = null;
          sharedTitle.value = handler.mediaItem.value?.title;
          starter?.ready(this, '${m['key']}'); // maybe everyone starts now
          _sendState();
          _maybeSendNext();
        }
      case 'have':
      case 'need':
        if (!link.isHost) break;
        final answer = m['pre'] == true ? _preAnswer : _answer;
        final expected = m['pre'] == true ? _preKey : _sentKey;
        if (m['key'] == expected && answer != null && !answer.isCompleted) {
          answer.complete(m['t'] == 'have');
        }
      case 'gap':
        if (link.isHost) _heardGap((m['ms'] as num?)?.toInt(), m['off']);
      case 'got':
        // How much of the song really reached the partner.
        if (link.isHost && m['key'] == _sentKey && !_partnerReady) {
          transfer.value = ((m['p'] as num?)?.toDouble() ?? 0).clamp(0.0, 1.0);
        }
      case 'resend':
        // The partner's download stopped moving: send the song again.
        if (link.isHost && m['key'] == _sentKey && !_partnerReady) {
          debugPrint('Jam: partner asked to resend the song');
          _sentKey = null;
          // Only this guest: the music doesn't stop for the others.
          unawaited(_hostSongChanged(handler.mediaItem.value, initial: true));
        }
      case 'cmd':
        if (link.isHost && !jam && partnerCanControl.value) {
          _runCommand(m);
        }
      case 'qcmd':
        if (link.isHost) _runQueueCommand(m);
      case 'wait':
        if (!link.isHost) _onWait('${m['key']}');
      case 'control':
        if (!link.isHost && !jam) {
          partnerCanControl.value = m['on'] == true;
        }
      // A partner / guest adds a song to the host's queue
      case 'add':
        if (link.isHost) _qStart(m);
      case 'addEof':
        if (link.isHost) unawaited(_qDone(m));
      case 'addHave':
      case 'addNeed':
        final answer = _addAnswer;
        // (A late answer about an earlier song isn't about this one.)
        final id = m['id'];
        if (!link.isHost &&
            answer != null &&
            !answer.isCompleted &&
            (id == null || id == _addId)) {
          answer.complete(m['t'] == 'addHave');
        }
      default:
        onOther?.call(m);
    }
  }

  /// Host: how far off the other phone says it is.
  void _heardGap(int? ms, Object? theirOff) {
    gapMs.value = ms;
    if (ms == null ||
        DateTime.now().difference(_lastSyncLog) < const Duration(seconds: 5)) {
      return;
    }
    _lastSyncLog = DateTime.now();
    _log(
      'the other phone is ${ms.abs()} ms ${ms >= 0 ? 'ahead' : 'behind'} '
      '(round trip ${link.rttMs.value ?? '?'} ms; sound against estimate: '
      'here ${TruePosition.lastOff}, there ${theirOff ?? '?'} ms)',
    );
  }

  /// Host: do what the partner pressed. The normal state messages then
  /// bring her phone along.
  void _runCommand(Map<String, dynamic> m) {
    switch (m['a']) {
      case 'play':
        handler.play();
      case 'pause':
        handler.pause();
      case 'seek':
        final pos = (m['pos'] as num?)?.toInt();
        if (pos != null) handler.seek(Duration(milliseconds: pos));
      case 'next':
        handler.skipToNext();
      case 'previous':
        handler.skipToPrevious();
    }
  }

  /// A new song is coming. Must be synchronous: its first pieces arrive
  /// right behind this message.
  /// Guest: the host moved to another song (it follows in a moment): stop
  /// the old one now, rather than play on or sit at its end.
  void _onWait(String key) {
    if (key != _loadedKey && handler.player.playing) {
      unawaited(handler.player.pause()); // the player itself: not a button
      unawaited(_setSpeed(1.0));
    }
  }

  void _rxStart(Map<String, dynamic> m) {
    _sink?.close();
    _sink = null;
    final key = '${m['key']}';
    _onWait(key);
    final ext = '${m['ext'] ?? 'audio'}';
    _rxKey = key;
    _rxMeta = m;

    // Already in your library? Play your own copy: no download.
    final mine = findLocal(
      '${m['title'] ?? ''}',
      '${m['artist'] ?? ''}',
      (m['dur'] as num?)?.toInt() ?? 0,
    );
    if (mine != null && File(mine.path).existsSync()) {
      link.sendJson({'t': 'have', 'key': key});
      _log('host plays "${m['title']}": playing my own copy');
      unawaited(_playFile(key, mine.path, m, mine.duration));
      return; // (an older host may still send pieces: they're ignored)
    }
    // Sent early, while the last song played?
    final early = _preReady;
    if (early != null && early.key == key && File(early.path).existsSync()) {
      _preReady = null;
      link.sendJson({'t': 'have', 'key': key});
      _log('host plays "${m['title']}": already here (sent early)');
      final written = _preWritten;
      unawaited(() async {
        await written;
        await _playFile(key, early.path, early.meta, null);
      }());
      return;
    }
    if (m['v'] == 2) link.sendJson({'t': 'need', 'key': key});
    _log('host plays "${m['title']}": getting it (${_mb(m['size'])})');
    _rxClock = Stopwatch()..start();

    _rxSize = (m['size'] as num?)?.toInt() ?? 0;
    _rxGot = 0;
    _rxReported = 0;
    _stallSeconds = 0;
    _rxPath = '${_dir.path}/song_$key.$ext';
    _sink = File(_rxPath!).openWrite();
    transfer.value = 0;
    sharedTitle.value = null;
  }

  void _onBinary(Uint8List bytes) {
    // Host: pieces of a song the other phone is adding.
    if (link.isHost) {
      _qSink?.add(bytes);
      return;
    }
    // Partner: the current song first; otherwise the next one, early.
    final sink = _sink;
    if (sink != null) {
      sink.add(bytes);
      _rxGot += bytes.length;
      if (_rxSize > 0) {
        final p = (_rxGot / _rxSize).clamp(0.0, 1.0);
        transfer.value = p;
        // Tell the host what really arrived, every 256 KB or so.
        if (_rxGot - _rxReported >= 256 * 1024 || _rxGot >= _rxSize) {
          _rxReported = _rxGot;
          link.sendJson({'t': 'got', 'key': _rxKey, 'p': p});
        }
      }
      return;
    }
    _preSink?.add(bytes);
  }

  Future<void> _rxDone(String? key) async {
    if (key == null || key != _rxKey) return;
    final sink = _sink;
    final path = _rxPath;
    final meta = _rxMeta;
    _sink = null;
    if (sink == null || path == null || meta == null) return;
    _log('got "${meta['title']}" in ${_rxClock?.elapsed.inSeconds ?? 0} s');
    try {
      await sink.flush();
      await sink.close();
      await _playFile(key, path, meta, null);
    } catch (e) {
      debugPrint('Jam: receiving the song failed: $e');
    }
  }

  /// Play a song on this phone (sent over, sent early, or your own copy),
  /// then tell the host it's ready.
  Future<void> _playFile(
    String key,
    String path,
    Map<String, dynamic> meta,
    Duration? duration,
  ) async {
    try {
      // Lyrics that came with it: saved next to the song, where the lyrics
      // screen looks for them (not for your own copy: it has its own).
      final lyrics = meta['lyrics'];
      final lyricsExt = meta['lyricsExt'];
      if (path.startsWith(_dir.path) &&
          lyrics is String &&
          (lyricsExt == 'ttml' || lyricsExt == 'lrc')) {
        final base = path.replaceAll(RegExp(r'\.[^./]+$'), '');
        await File('$base.$lyricsExt').writeAsString(lyrics);
      }
      final artUri = await _saveArt(key, meta);
      if (_disposed || key != _rxKey) return; // a newer song is arriving

      await handler.loadRemote(
        path: path,
        title: '${meta['title'] ?? 'Song'}',
        artist: '${meta['artist'] ?? ''}',
        duration:
            duration ??
            Duration(milliseconds: (meta['dur'] as num?)?.toInt() ?? 0),
        artUri: artUri,
      );
      _loadedKey = key;
      _loadedPath = path;
      transfer.value = null;
      sharedTitle.value = '${meta['title'] ?? 'Song'}';
      link.sendJson({'t': 'ready', 'key': key});
      unawaited(_deleteFiles());
    } catch (e) {
      debugPrint('Jam: playing the song failed: $e');
    }
  }

  /// The next song is coming early. Synchronous, like _rxStart.
  void _preStart(Map<String, dynamic> m) {
    _preSink?.close();
    _preSink = null;
    final key = '${m['key']}';
    final mine = findLocal(
      '${m['title'] ?? ''}',
      '${m['artist'] ?? ''}',
      (m['dur'] as num?)?.toInt() ?? 0,
    );
    if (mine != null || _preReady?.key == key) {
      link.sendJson({'t': 'have', 'key': key, 'pre': true});
      return;
    }
    link.sendJson({'t': 'need', 'key': key, 'pre': true});
    _preRxKey = key;
    _preRxMeta = m;
    _preRxPath = '${_dir.path}/next_$key.${m['ext'] ?? 'audio'}';
    _preSink = File(_preRxPath!).openWrite();
  }

  Future<void> _preDone(String? key) async {
    final sink = _preSink;
    final path = _preRxPath;
    final meta = _preRxMeta;
    _preSink = null;
    if (key == null ||
        sink == null ||
        path == null ||
        meta == null ||
        key != _preRxKey) {
      return;
    }
    // Ready right away (the host may start it this very moment); the file
    // is finished writing before it's played.
    final old = _preReady;
    _preReady = (key: key, path: path, meta: meta);
    _preRxPath = null;
    _preWritten = () async {
      try {
        await sink.flush();
        await sink.close();
      } catch (_) {}
    }();
    _log('next song "${meta['title']}" is ready early');
    try {
      if (old != null && old.path != path && old.path != _loadedPath) {
        await File(old.path).delete().catchError((_) => File(old.path));
      }
    } catch (_) {}
  }

  /// The host stopped sending the next song (it changed): throw it away.
  Future<void> _preDrop() async {
    final sink = _preSink;
    final path = _preRxPath;
    _preSink = null;
    _preRxPath = null;
    if (sink == null) return;
    try {
      await sink.close();
      if (path != null) await File(path).delete();
    } catch (_) {}
  }

  /// The cover that came with the song, saved for the notification.
  Future<Uri?> _saveArt(String key, Map<String, dynamic> meta) async {
    final art = meta['art'];
    if (art is! String) return null;
    final artFile = File('${_dir.path}/art_$key.jpg');
    await artFile.writeAsBytes(base64Decode(art));
    return Uri.file(artFile.path);
  }

  /// Match the host: same song position, same playing / paused.
  /// Uses the player directly: going through the handler would send her
  /// own corrections back to the host as button presses.
  Future<void> _applyState(Map<String, dynamic> m) async {
    if (link.isHost || _disposed) return;
    _lastState = m;
    if (m['key'] != _loadedKey) return;
    // Stopped on this phone (headphones pulled out, a call…): stay quiet.
    if (handler.stoppedHere.value) {
      _fine.reset();
      return;
    }
    // Starting right now: that looks at the newest message by itself.
    if (_starting) return;
    final p = handler.player;
    final pos = (m['pos'] as num?)?.toInt() ?? 0;
    final playing = m['playing'] == true;
    final at = (m['at'] as num?)?.toInt() ?? 0;

    // Where the host is NOW: its position then + time passed since then,
    // measured on the host's clock (our clock + the offset).
    final target = playing ? pos + (link.partnerNow() - at) : pos;

    if (!playing) {
      if (p.playing) await p.pause();
      await _setSpeed(1.0);
      if ((p.position.inMilliseconds - target).abs() > 150) {
        await p.seek(Duration(milliseconds: target));
      }
      _fine.reset();
      gapMs.value = 0;
      link.sendJson({'t': 'gap', 'ms': 0});
      return;
    }

    if (!p.playing) {
      await _startAlong();
      return;
    }

    // The host jumped (a seek), or this phone had a hiccup: follow at once.
    _fine.heard(pos, at);
    final rough = p.position.inMilliseconds - target;
    if (rough.abs() > 800) {
      if (DateTime.now().isAfter(_quietUntil)) await _jump(rough);
      return;
    }
    // Small differences: measured exactly, then closed without a sound.
    if (!_catchingUp && DateTime.now().isAfter(_quietUntil)) {
      await _fineTune();
    }
  }

  Map<String, dynamic>? _lastState; // the host's newest "I'm at…"
  bool _starting = false;

  /// How far ahead to aim when starting: seeking, and the sound coming on,
  /// take a moment, and how long differs per phone. It begins with a fair
  /// guess; every start then shows how far off it was, so the next one
  /// lands closer.
  static int _startLead = _startLeadMs;
  bool _judgeStart = false; // the first reading after a start tells

  /// Where the host is right now (plus the lead), or null if there's
  /// nothing to start: it paused meanwhile, the song changed, or you left.
  int? _aim() {
    final m = _lastState;
    if (_disposed ||
        m == null ||
        m['key'] != _loadedKey ||
        m['playing'] != true ||
        handler.stoppedHere.value) {
      return null;
    }
    final pos = (m['pos'] as num?)?.toInt() ?? 0;
    final at = (m['at'] as num?)?.toInt() ?? 0;
    return pos + (link.partnerNow() - at) + _startLead;
  }

  /// Start playing where the host is. One start at a time: the host says
  /// "playing" twice when a song starts, and two starts at once got in each
  /// other's way.
  Future<void> _startAlong() async {
    if (_starting) return;
    _starting = true;
    try {
      // A new song (or a pause and play) can come in while this one is
      // still being found: then once more, for that one.
      for (var tries = 0; tries < 3; tries++) {
        if (_aim() == null || await _startOnce()) return;
      }
    } catch (e) {
      _log('starting failed: $e');
    } finally {
      _starting = false;
      // The host paused during the start: so does this phone, at once.
      final m = _lastState;
      if (!_disposed &&
          m != null &&
          m['playing'] != true &&
          handler.player.playing) {
        unawaited(_applyState(m));
      }
    }
  }

  /// true = it plays.
  Future<bool> _startOnce() async {
    final p = handler.player;
    final key = _loadedKey;
    await _setSpeed(1.0);
    final first = _aim();
    if (first == null) return false;
    final took = Stopwatch()..start();
    await p.seek(Duration(milliseconds: first));
    final ms = took.elapsedMilliseconds;
    var now = _aim();
    if (now == null || key != _loadedKey) return false;
    // A song just loaded can take a while to seek the first time, and the
    // host has moved on meanwhile (or jumped): aim again from right now.
    final again = ms > 250 || (now - first - ms).abs() > 300;
    if (again) {
      await p.seek(Duration(milliseconds: now));
      now = _aim();
      if (now == null || key != _loadedKey) return false;
    }
    _log(
      'starting: the first seek took $ms ms'
      '${again ? ', aimed again' : ''} (aiming $_startLead ms ahead)',
    );
    _quiet(3000);
    await handler.startClean(() {
      final aim = _aim();
      return aim == null || key != _loadedKey
          ? null
          : Duration(milliseconds: aim);
    });
    if (_disposed) return true;
    _quiet(1200); // the sound is still coming on
    _fine.reset();
    _judgeStart = true;
    return p.playing; // (not if the next song came in meanwhile)
  }

  /// Stopped on this phone, or brought back in.
  void _onStoppedHere() {
    if (_disposed || link.status.value != LinkStatus.connected) return;
    final stopped = handler.stoppedHere.value;
    _log(
      stopped ? 'the music was stopped on this phone' : 'back in with the host',
    );
    final m = _lastState;
    if (!stopped && m != null) unawaited(_applyState(m));
  }

  final _fine = FineSync();
  DateTime _quietUntil = DateTime(0); // measuring makes no sense until then
  void _quiet(int ms) =>
      _quietUntil = DateTime.now().add(Duration(milliseconds: ms));

  /// Far off: go to where the host is, once.
  Future<void> _jump(int gap) async {
    _log(
      gap.abs() > 5000
          ? 'sync: the host jumped ${(gap.abs() / 1000).round()} s (a seek or a new song), following'
          : 'sync: ${gap.abs()} ms ${gap > 0 ? 'ahead' : 'behind'}, jumping to catch up',
    );
    _quiet(1500);
    _judgeStart = false;
    await _setSpeed(1.0);
    final aim = _aim();
    if (aim == null) return;
    // (No starting up this time: only the seek itself takes a moment.)
    await handler.player.seek(Duration(milliseconds: aim - _startLead + 60));
    _quiet(1200);
  }

  bool _measuring = false;

  /// Measure how far off this phone really is, and close the gap by playing
  /// a tiny bit faster or slower for a moment.
  Future<void> _fineTune() async {
    if (_measuring) return;
    _measuring = true;
    try {
      final p = handler.player;
      final key = _loadedKey;
      final gaps = <int>[];
      for (var i = 0; i < 3; i++) {
        if (i > 0) await Future<void>.delayed(const Duration(milliseconds: 40));
        final here = await TruePosition.of(p);
        final host = _fine.hostAt(here.at + link.clockOffsetMs);
        if (_disposed ||
            host == null ||
            !p.playing ||
            _starting ||
            _catchingUp ||
            key != _loadedKey ||
            _lastState?['playing'] != true ||
            handler.stoppedHere.value ||
            DateTime.now().isBefore(_quietUntil)) {
          return;
        }
        gaps.add(here.pos - host);
      }
      final gap = FineSync.median(gaps);
      gapMs.value = gap;
      link.sendJson({'t': 'gap', 'ms': gap, 'off': TruePosition.lastOff});
      if (_judgeStart) {
        _judgeStart = false;
        if (gap.abs() < 600) {
          _startLead = (_startLead - gap * 0.6).round().clamp(0, 500);
          _log(
            'that start was ${gap.abs()} ms ${gap >= 0 ? 'ahead' : 'behind'}: '
            'next time $_startLead ms ahead',
          );
        }
      }
      if (DateTime.now().difference(_lastSyncLog) >
          const Duration(seconds: 10)) {
        _lastSyncLog = DateTime.now();
        _log(
          'sync: ${gap.abs()} ms ${gap >= 0 ? 'ahead of' : 'behind'} the host '
          '(round trip ${link.rttMs.value ?? '?'} ms, clock offset ${link.clockOffsetMs} ms)',
        );
      }
      if (gap.abs() > FineSync.tooFar) {
        await _jump(gap);
        return;
      }
      final fix = _fine.correction(gap);
      if (fix == null) return;
      _catchingUp = true;
      await _setSpeed(fix.speed);
      _catchUp = Timer(fix.time, () {
        _quiet(1500); // let it settle, then measure again
        unawaited(_setSpeed(1.0));
      });
    } finally {
      _measuring = false;
    }
  }

  bool _catchingUp = false; // playing a bit faster or slower right now
  Timer? _catchUp;
  double _speed = 1.0;

  Future<void> _setSpeed(double speed) async {
    if (speed == 1.0) {
      _catchUp?.cancel();
      _catchingUp = false;
    }
    if (speed == _speed) return;
    _speed = speed;
    await handler.player.setSpeed(speed);
  }

  // ------------------------------------------- partner: shared queue

  /// A cover for a song in the shared queue (sent on its own, small).
  void _onArt(Map<String, dynamic> m) {
    final key = m['k'];
    final b = m['b'];
    if (key is! String || b is! String) return;
    try {
      remoteArt[key] = base64Decode(b);
    } catch (_) {
      return;
    }
    // Redraw the list with the new cover.
    final q = remoteQueue.value;
    if (q != null) {
      remoteQueue.value = SharedQueue(items: q.items, shuffle: q.shuffle);
    }
  }

  void _onQueue(Map<String, dynamic> m) {
    final list = m['items'];
    if (list is! List) return;
    final items = <SharedQueueEntry>[];
    for (final raw in list.whereType<Map>()) {
      final key = '${raw['k']}';
      final art = raw['art'];
      if (art is String) {
        try {
          remoteArt[key] = base64Decode(art);
        } catch (_) {}
      }
      items.add(
        SharedQueueEntry(
          index: (raw['i'] as num?)?.toInt() ?? -1,
          key: key,
          title: '${raw['title'] ?? ''}',
          artist: '${raw['artist'] ?? ''}',
          durationMs: (raw['dur'] as num?)?.toInt() ?? 0,
          addedBy: raw['by'] as String?,
          addedByUid: raw['byUid'] as String?,
        ),
      );
    }
    if (remoteQueue.value == null) {
      debugPrint('Jam: got the host\'s queue (${items.length} songs)');
    }
    _helloTimer?.cancel();
    remoteQueue.value = SharedQueue(
      items: items,
      shuffle: m['shuffle'] == true,
    );
  }

  /// Partner / guest: may change the whole queue (reorder, jump, remove)?
  @override
  String get myUid => link.myUid;

  @override
  bool get canEditQueue => !link.isHost && !jam && partnerCanControl.value;

  /// Partner / guest: may add songs to the host's queue?
  bool get canAddToQueue => !link.isHost && (jam || partnerCanControl.value);

  /// Partner / guest: may remove this song? (Jam guests: their own.)
  @override
  bool canRemove(SharedQueueEntry e) =>
      canEditQueue ||
      (jam && e.addedByUid != null && e.addedByUid == link.myUid);

  /// Partner / guest: ask the host to change its queue.
  @override
  void sendQueueCommand(String action, SharedQueueEntry e, {int? to}) {
    link.sendJson({
      't': 'qcmd',
      'a': action,
      'i': e.index,
      'k': e.key,
      'to': ?to,
    });
  }

  // ============================== adding a song to the host's queue

  Future<void> _addChain = Future.value();
  Completer<bool?>? _addAnswer;
  int _addId = 0;

  /// Partner / guest: put one of your songs in the host's queue. The host
  /// plays it for everyone; if they don't have it, the file is sent over
  /// first. Songs go one at a time, in the order you added them.
  Future<bool> addToHostQueue(Song song) {
    final done = Completer<bool>();
    _addChain = _addChain.then((_) async {
      done.complete(await _sendToHost(song));
    });
    return done.future;
  }

  Future<bool> _sendToHost(Song song) async {
    if (!link.isOpen || _disposed || !canAddToQueue) return false;
    var ok = false;
    await _exclusive(() async {
      final size = await File(song.path).length();
      final art = await ArtworkSource.load(song.id, 512);
      final dot = song.path.lastIndexOf('.');
      final ext = dot < 0
          ? 'audio'
          : song.path.substring(dot + 1).toLowerCase();
      final id = ++_addId;
      final answer = _addAnswer = Completer<bool?>();
      link.sendJson(files: true, {
        't': 'add',
        'id': id,
        'title': song.title,
        'artist': song.artist,
        'dur': song.duration.inMilliseconds,
        'size': size,
        'ext': ext,
        if (art != null && art.length < 80000) 'art': base64Encode(art),
      });
      final has = await answer.future.timeout(
        // (Out of touch: it's on its way as soon as you're back.)
        Duration(seconds: link.reconnecting.value ? 60 : 8),
        onTimeout: () => null,
      );
      // No answer: the host isn't taking it, so don't say it was added.
      if (has == null) {
        _log('adding "${song.title}": no answer from the host');
        return;
      }
      if (has) {
        ok = true;
        return;
      }
      if (!await _sendPieces(song.path, () => true)) return;
      link.sendJson({'t': 'addEof', 'id': id}, files: true);
      ok = true;
    });
    return ok;
  }

  IOSink? _qSink;
  String? _qPath;
  Map<String, dynamic>? _qMeta;

  /// Host: the other phone's song is coming. Synchronous, like _rxStart:
  /// its pieces arrive right behind this message.
  void _qStart(Map<String, dynamic> m) {
    _qSink?.close();
    _qSink = null;
    final dir = addedDir;
    // Not allowed (Listen Together, control off): say "have it" so no
    // pieces are sent, and add nothing.
    if (!jam && !partnerCanControl.value) {
      link.sendJson({'t': 'addHave', 'id': m['id']});
      return;
    }
    final title = '${m['title'] ?? 'Song'}';
    final artist = '${m['artist'] ?? ''}';
    final dur = (m['dur'] as num?)?.toInt() ?? 0;
    final mine = findLocal(title, artist, dur);
    if (mine != null && File(mine.path).existsSync()) {
      link.sendJson({'t': 'addHave', 'id': m['id']});
      onAdded?.call((
        local: mine,
        path: null,
        title: mine.title,
        artist: mine.artist,
        duration: mine.duration,
        artUri: null,
      ));
      return;
    }
    if (dir == null) {
      link.sendJson({'t': 'addHave', 'id': m['id']});
      return;
    }
    link.sendJson({'t': 'addNeed', 'id': m['id']});
    final ext = '${m['ext'] ?? 'audio'}';
    final name =
        '${link.hashCode}_${DateTime.now().millisecondsSinceEpoch}_${m['id']}';
    _qPath = '${dir.path}/q_$name.$ext';
    _qMeta = m;
    _qSink = File(_qPath!).openWrite();
  }

  Future<void> _qDone(Map<String, dynamic> m) async {
    final sink = _qSink;
    final path = _qPath;
    final meta = _qMeta;
    _qSink = null;
    if (sink == null || path == null || meta == null || meta['id'] != m['id']) {
      return;
    }
    try {
      await sink.flush();
      await sink.close();
      Uri? artUri;
      final art = meta['art'];
      if (art is String) {
        final f = File(path.replaceAll(RegExp(r'\.[^./]+$'), '.jpg'));
        await f.writeAsBytes(base64Decode(art));
        artUri = Uri.file(f.path);
      }
      if (_disposed) return;
      onAdded?.call((
        local: null,
        path: path,
        title: '${meta['title'] ?? 'Song'}',
        artist: '${meta['artist'] ?? ''}',
        duration: Duration(milliseconds: (meta['dur'] as num?)?.toInt() ?? 0),
        artUri: artUri,
      ));
    } catch (e) {
      debugPrint('Jam: receiving an added song failed: $e');
    }
  }

  // ================================================================ shared

  /// Removes temporary files, except the ones in use: the song playing, the
  /// one arriving, and the next song sent early. Checked for each file at
  /// the moment it would be deleted, since the next song can start arriving
  /// while this runs.
  Future<void> _deleteFiles() async {
    String base(String path) => path.replaceAll(RegExp(r'\.[^./]+$'), '');
    bool inUse(File f) {
      final keep = {?_loadedPath, ?_rxPath, ?_preRxPath, ?_preReady?.path};
      if (keep.contains(f.path)) return true;
      final name = f.uri.pathSegments.last;
      // Covers and lyrics of the songs in use.
      for (final k in {?_loadedKey, ?_rxKey, ?_preReady?.key, ?_preRxKey}) {
        if (name.contains('_$k.')) return true;
      }
      final b = base(f.path);
      return keep.any((p) => base(p) == b);
    }

    try {
      await for (final f in _dir.list()) {
        if (f is File && !inUse(f)) await f.delete();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    _catchUp?.cancel();
    handler.stoppedHere.removeListener(_onStoppedHere);
    starter?.gone(this); // don't hold a song for someone who left
    final ownLoop = _ownLoop;
    if (ownLoop != null) {
      try {
        await handler.player.setLoopMode(ownLoop);
      } catch (_) {}
    }
    if (handler.remote == _forwardToHost) handler.remote = null;
    try {
      if (!link.isHost) await handler.player.setSpeed(1.0);
    } catch (_) {}
    _heartbeat?.cancel();
    _queueTimer?.cancel();
    _watchdog?.cancel();
    _helloTimer?.cancel();
    _songSettle?.cancel();
    link.status.removeListener(_onStatus);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    link.onJson = null;
    link.onBinary = null;
    await _sink?.close();
    _sink = null;
    await _preSink?.close();
    _preSink = null;
    await _qSink?.close();
    _qSink = null;
  }
}
