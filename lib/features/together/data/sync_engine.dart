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
import 'peer_link.dart';
import 'shared_queue.dart';

/// Listen Together, the music part.
///
/// HOST (the phone that started): whenever a song starts playing, it tells
/// the partner which song it is. If the partner already has that song in
/// their own library, they play their copy and nothing is sent; otherwise
/// the file is sent in 32 KB pieces. Every few seconds, and on every
/// play / pause / seek, the host says "I'm at 1:42, playing, at time T".
///
/// PARTNER: saves the pieces to a temporary file, plays it, and uses the
/// shared clock (from PeerLink's pings) to work out where the host is RIGHT
/// NOW. Small drift is fixed by playing 1–4 % faster or slower for a few
/// seconds (you can't hear that); only a big jump (> 0.8 s) is fixed with
/// a seek. Seeking for small drift was what caused the little blips.
class SyncEngine implements SharedQueueSource {
  SyncEngine({
    required this.link,
    required this.handler,
    required this.songById,
    required this.findLocal,
  });

  final PeerLink link;
  final RippleAudioHandler handler;
  final Song? Function(int id) songById;

  /// Partner: the same song in your own library, if you have it.
  final Song? Function(String title, String artist, int durationMs) findLocal;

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

  /// 0..1 while a song is being sent (host) or received (partner).
  final transfer = ValueNotifier<double?>(null);

  /// How far the partner's phone is from the host, in ms (+ = ahead).
  final gapMs = ValueNotifier<int?>(null);

  /// The song you're both hearing (null until the partner has it).
  final sharedTitle = ValueNotifier<String?>(null);

  /// Host: whether the partner may play / pause / seek / skip.
  /// Partner: what the host has allowed.
  @override
  final partnerCanControl = ValueNotifier<bool>(true);

  // ------------------------------------------------ shared Up Next (v3)
  //
  // The host sends its Up Next (up to 50 songs, no covers) whenever it
  // changes, and each cover once, in its own small message. Only after
  // the partner says "hello" (v3): an older partner never gets them.
  // For now the partner only sees it.

  /// Partner: the host's Up Next (null until it arrives).
  @override
  final remoteQueue = ValueNotifier<SharedQueue?>(null);

  /// Partner: small covers for [remoteQueue], by song key.
  @override
  final remoteArt = <String, Uint8List>{};

  @override
  String get myUid => link.myUid;

  /// Partner, with "can control" on (and a host new enough to take it):
  /// reorder, remove, tap to play.
  @override
  bool get canEditQueue =>
      !link.isHost && remoteQueue.value != null && partnerCanControl.value;

  @override
  bool canRemove(SharedQueueEntry e) => canEditQueue;

  /// Partner: ask the host to change its queue. The host checks it, and its
  /// next copy of the queue shows the result.
  @override
  void sendQueueCommand(String action, SharedQueueEntry e, {int? to}) {
    _log('asking the host to $action "${e.title}"');
    link.sendJson({
      't': 'qcmd',
      'a': action,
      'i': e.index,
      'k': e.key,
      'to': ?to,
    });
  }

  /// Host: do what the partner asked to the queue, if it still matches.
  void _runQueueCommand(Map<String, dynamic> m) {
    final items = handler.queue.value;
    final i = (m['i'] as num?)?.toInt();
    if (i == null ||
        i < 0 ||
        i >= items.length ||
        _keyOf(items[i]) != m['k'] ||
        !partnerCanControl.value) {
      _log('partner\'s queue change didn\'t match, sending a fresh queue');
      _lastQueue = null;
      unawaited(_sendQueue()); // their copy is old: send a fresh one
      return;
    }
    _log('partner asked to ${m['a']} "${items[i].title}"');
    switch (m['a']) {
      case 'remove':
        if (i != handler.player.currentIndex) handler.removeFromQueue(i);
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

  /// Host: a song the partner added (see [addToHostQueue]).
  void Function(SongAdded song)? onAdded;

  /// Partner: can add songs to the host's Up Next right now? (The host has
  /// a new enough Ripple, shown by its queue arriving, and allows control.)
  bool get canAdd =>
      !link.isHost &&
      link.isOpen &&
      link.status.value == LinkStatus.connected &&
      remoteQueue.value != null &&
      partnerCanControl.value;

  static const protocol = 3;

  /// Log line with the time (lines up with the link's own lines).
  static void _log(String text) {
    final t = DateTime.now().toIso8601String().substring(11, 23);
    debugPrint('Together $t: $text');
  }

  static String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

  static const _chunk = 32 * 1024;
  // Little queued at a time, so the pings that keep both phones on the same
  // clock (and play / pause) never wait long behind a file.
  static const _maxQueued = 64 * 1024;
  static const _startLeadMs = 150; // seeking + starting takes about this long

  final _subs = <StreamSubscription<dynamic>>[];
  Timer? _heartbeat;
  bool _disposed = false;
  late final Directory _dir;

  Future<void> start() async {
    _dir = Directory('${(await getTemporaryDirectory()).path}/together');
    await _dir.create(recursive: true);
    await _deleteFiles(); // leftovers from an earlier session

    link.onJson = _onJson;
    link.onBinary = _onBinary;
    if (link.isHost) {
      await _prepareAddedDir();
      _startHost();
    } else {
      // Her buttons (app, notification, headphones) go to the host.
      handler.remote = _forwardToHost;
      handler.stoppedHere.addListener(_onStoppedHere);
      link.status.addListener(_onPartnerStatus);
      // Your own Loop would replay the shared song at its end: off while
      // listening along (put back when you leave).
      _ownLoop = handler.player.loopMode;
      await handler.player.setLoopMode(LoopMode.off);
    }
  }

  /// Partner: send a button press to the host. false = not sent, so the
  /// handler does it locally (not connected yet, or not allowed).
  bool _forwardToHost(String action, Duration? position) {
    // The connection is gone for good: this phone's own buttons again.
    if (link.status.value != LinkStatus.connected) return false;
    // Shuffle / repeat: only a host that understands them (v3: its queue
    // arrived); else they change this phone, like before.
    final mode = action.startsWith('shuffle') || action.startsWith('repeat_');
    if (mode && remoteQueue.value == null) return false;
    if (!link.isOpen ||
        !partnerCanControl.value ||
        (!mode && _loadedKey == null)) {
      return false;
    }
    // Out of touch: a press would only arrive much later, all of them at
    // once. Play, pause and seek work on this phone meanwhile; the rest
    // does nothing until you're back.
    if (link.reconnecting.value) {
      return !const {'play', 'pause', 'seek'}.contains(action);
    }
    link.sendJson({
      't': 'cmd',
      'a': action,
      if (position != null) 'pos': position.inMilliseconds,
    });
    return true;
  }

  /// Host: the switch "She can control playback".
  void setPartnerCanControl(bool on) {
    partnerCanControl.value = on;
    link.sendJson({'t': 'control', 'on': on});
  }

  // ================================================================ HOST

  String? _sentKey; // the song on (or going to) the partner's phone
  bool _partnerReady = false;
  int _sendGen = 0; // bumps when a newer song starts, to stop an old send
  Completer<bool>? _answer; // partner: "have it" (true) or "send it" (false)

  void _startHost() {
    // BehaviorSubject: fires right away with the current song too.
    _subs.add(handler.mediaItem.listen(_hostSongChanged));
    _subs.add(handler.player.playingStream.listen((_) => _sendState()));
    // Play / pause pressed while holding a song for her: you decide.
    handler.onPlayPause = _onHostPlayPause;
    _subs.add(
      handler.player.positionDiscontinuityStream.listen((_) => _sendState()),
    );
    _heartbeat = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _sendState(),
    );
    link.status.addListener(_onStatus);
    // The queue changed (added, removed, moved, shuffled, next song…).
    _subs.add(handler.queue.listen((_) => _queueChanged()));
    _subs.add(handler.player.currentIndexStream.listen((_) => _queueChanged()));
    _subs.add(
      handler.player.shuffleModeEnabledStream.listen((_) {
        _queueChanged();
        _sendState(); // her shuffle button
      }),
    );
    _subs.add(handler.player.loopModeStream.listen((_) => _sendState()));
  }

  // ------------------------------------------------ host: shared Up Next

  LoopMode? _ownLoop; // partner: your Loop setting, put back on leaving
  Stopwatch? _rxClock; // partner: how long the current song took
  bool _partnerHasQueue = false; // the partner said hello (v3 or newer)
  Timer? _queueTimer;
  bool _queueSending = false;
  bool _queueAgain = false;
  String? _lastQueue; // the last copy sent
  final _artSent = <String>{};

  void _queueChanged() {
    if (_disposed || !_partnerHasQueue) return;
    _nextMayHaveChanged();
    _queueTimer?.cancel();
    _queueTimer = Timer(
      const Duration(milliseconds: 300),
      () => unawaited(_sendQueue()),
    );
  }

  Future<void> _sendQueue() async {
    if (_disposed || !link.isOpen || !_partnerHasQueue) return;
    if (_queueSending) {
      _queueAgain = true;
      return;
    }
    _queueSending = true;
    try {
      do {
        _queueAgain = false;
        final items = <Map<String, Object?>>[];
        final needArt = <int>[];
        final fileArt = <String, Uri>{}; // sent songs: key → their cover
        for (final e in handler.upNext().take(50)) {
          final id = e.item.extras?['songId'];
          final key = _keyOf(e.item);
          if (key == null) continue;
          if (id is int) {
            if (!_artSent.contains(key)) needArt.add(id);
          } else {
            // A song the partner sent (a file on this phone).
            final art = e.item.artUri;
            if (art != null && !_artSent.contains(key)) fileArt[key] = art;
          }
          items.add({
            'i': e.index,
            'k': key,
            'title': e.item.title,
            'artist': e.item.artist ?? '',
            'dur': _saneMs(e.item.duration),
            if (e.item.extras?['addedBy'] is String)
              'by': e.item.extras!['addedBy'],
          });
        }
        if (_disposed || !link.isOpen) return;
        final message = {
          't': 'queue',
          'items': items,
          'shuffle': handler.player.shuffleModeEnabled,
        };
        final text = jsonEncode(message);
        if (text != _lastQueue) {
          _lastQueue = text;
          _log('queue sent (${items.length} songs)');
          link.sendJson(message);
        }
        // Covers follow one by one (small), each only once.
        for (final id in needArt) {
          if (_artSent.contains('$id')) continue;
          _artSent.add('$id');
          final bytes = await ArtworkSource.load(id, 128);
          if (_disposed || !link.isOpen) return;
          if (bytes != null && bytes.length < 40000) {
            link.sendJson({'t': 'art', 'k': '$id', 'b': base64Encode(bytes)});
          }
        }
        for (final f in fileArt.entries) {
          if (_artSent.contains(f.key)) continue;
          _artSent.add(f.key);
          try {
            final bytes = await File.fromUri(f.value).readAsBytes();
            if (_disposed || !link.isOpen) return;
            if (bytes.length < 60000) {
              link.sendJson({'t': 'art', 'k': f.key, 'b': base64Encode(bytes)});
            }
          } catch (_) {}
        }
      } while (_queueAgain);
    } catch (e) {
      _log('sending the queue failed: $e');
    } finally {
      _queueSending = false;
    }
  }

  /// A song's length, or 0 if the file reports nonsense (some voice notes
  /// claim to be years long).
  static int _saneMs(Duration? d) {
    final ms = d?.inMilliseconds ?? 0;
    return ms <= 0 || ms >= 12 * 3600 * 1000 ? 0 : ms;
  }

  // ------------------------------------- the partner adds a song (v3)

  Future<void> _addChain = Future.value();
  Completer<String>? _addAnswer;
  int _addId = 0;

  /// Partner: put one of your songs in the host's Up Next; it plays next
  /// (after any others you added). If the host doesn't have it, the file is
  /// sent over first. One at a time, in the order you added them.
  Future<bool> addToHostQueue(Song song) {
    final done = Completer<bool>();
    _addChain = _addChain.then((_) async {
      var ok = false;
      try {
        ok = await _sendToHost(song);
      } catch (e) {
        _log('adding "${song.title}" failed: $e');
      }
      done.complete(ok);
    });
    return done.future;
  }

  Future<bool> _sendToHost(Song song) async {
    if (_disposed || !canAdd) return false;
    final file = File(song.path);
    final size = await file.length();
    final art = await ArtworkSource.load(song.id, 512);
    final dot = song.path.lastIndexOf('.');
    final ext = dot < 0 ? 'audio' : song.path.substring(dot + 1).toLowerCase();
    final id = ++_addId;
    final answer = _addAnswer = Completer<String>();
    link.sendJson({
      't': 'add',
      'id': id,
      'title': song.title,
      'artist': song.artist,
      'dur': song.duration.inMilliseconds,
      'size': size,
      'ext': ext,
      if (art != null && art.length < 80000) 'art': base64Encode(art),
    });
    final reply = await answer.future.timeout(
      // (Out of touch: it's on its way as soon as you're back.)
      Duration(seconds: link.reconnecting.value ? 60 : 8),
      onTimeout: () => 'none',
    );
    _log('adding "${song.title}": host says $reply');
    if (reply == 'addHave') return true;
    if (reply != 'addNeed') return false;
    _log('sending "${song.title}" to the host (${_mb(size)})');
    final clock = Stopwatch()..start();
    // Send the file. Little is queued at a time, so the pings that keep the
    // two phones in sync never wait long behind it.
    final raf = await file.open();
    try {
      while (true) {
        if (_disposed || !link.isOpen) return false;
        final piece = await raf.read(_chunk);
        if (piece.isEmpty) break;
        if (!await link.sendBinary(piece, maxQueued: 64 * 1024)) return false;
      }
    } finally {
      await raf.close();
    }
    link.sendJson({'t': 'addEof', 'id': id});
    _log('sent "${song.title}" to the host in ${clock.elapsed.inSeconds} s');
    return true;
  }

  Directory? _addedDir; // host: songs the partner sent
  IOSink? _qSink;
  String? _qPath;
  Map<String, dynamic>? _qMeta;

  /// Host: the folder for songs the partner sends. Old ones are removed,
  /// except any still in the queue.
  Future<void> _prepareAddedDir() async {
    try {
      final dir = Directory(
        '${(await getTemporaryDirectory()).path}/together_added',
      );
      await dir.create(recursive: true);
      final inQueue = {
        for (final item in handler.queue.value)
          if (item.extras?['jamPath'] is String)
            item.extras!['jamPath'] as String,
      };
      await for (final f in dir.list()) {
        if (f is! File) continue;
        final base = f.path.replaceAll(RegExp(r'\.[^./]+$'), '');
        final used = inQueue.any(
          (p) => p.replaceAll(RegExp(r'\.[^./]+$'), '') == base,
        );
        if (!used) await f.delete();
      }
      _addedDir = dir;
    } catch (e) {
      _log('no folder for added songs: $e');
    }
  }

  /// Host: the partner's song is coming. Synchronous: its pieces arrive
  /// right behind this message.
  void _qStart(Map<String, dynamic> m) {
    _qSink?.close();
    _qSink = null;
    if (!partnerCanControl.value) {
      _log('partner tried to add a song, but control is off');
      link.sendJson({'t': 'addNo', 'id': m['id']});
      return;
    }
    final title = '${m['title'] ?? 'Song'}';
    final artist = '${m['artist'] ?? ''}';
    final dur = (m['dur'] as num?)?.toInt() ?? 0;
    final mine = findLocal(title, artist, dur);
    if (mine != null && File(mine.path).existsSync()) {
      link.sendJson({'t': 'addHave', 'id': m['id']});
      _log('partner added "$title": I have it');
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
    final dir = _addedDir;
    if (dir == null) {
      link.sendJson({'t': 'addNo', 'id': m['id']});
      return;
    }
    link.sendJson({'t': 'addNeed', 'id': m['id']});
    _log(
      'partner added "$title": receiving it (${_mb((m['size'] as num?)?.toInt() ?? 0)})',
    );
    final ext = '${m['ext'] ?? 'audio'}'.replaceAll(RegExp(r'[^a-z0-9]'), '');
    _qPath =
        '${dir.path}/p_${DateTime.now().millisecondsSinceEpoch}_${m['id']}.${ext.isEmpty ? 'audio' : ext}';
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
      _log('received "${meta['title']}" from the partner');
      onAdded?.call((
        local: null,
        path: path,
        title: '${meta['title'] ?? 'Song'}',
        artist: '${meta['artist'] ?? ''}',
        duration: Duration(milliseconds: (meta['dur'] as num?)?.toInt() ?? 0),
        artUri: artUri,
      ));
    } catch (e) {
      _log('receiving an added song failed: $e');
    }
  }

  // --------------------------------------------- partner: shared Up Next

  /// Partner: tell the host this Ripple can show its queue. Said again if
  /// no queue comes back (a message sent as the channel opens can be
  /// missed).
  Timer? _helloTimer;
  void _sayHello([int attempt = 1]) {
    _helloTimer?.cancel();
    if (_disposed || !link.isOpen || remoteQueue.value != null) return;
    _log('hello to the host (try $attempt)');
    link.sendJson({'t': 'hello', 'v': protocol});
    if (attempt >= 5) return;
    _helloTimer = Timer(
      Duration(seconds: 2 * attempt),
      () => _sayHello(attempt + 1),
    );
  }

  void _onPartnerStatus() {
    switch (link.status.value) {
      case LinkStatus.connected:
        handler.remote = _forwardToHost;
        _sayHello();
      case LinkStatus.failed:
        // Lost for good: the song plays on, with this phone's own buttons.
        if (handler.remote == _forwardToHost) handler.remote = null;
        handler.setHostModes(null);
        unawaited(_setSpeed(1.0));
      default:
        break;
    }
  }

  void _onQueue(Map<String, dynamic> m) {
    final list = m['items'];
    if (list is! List) return;
    final items = [
      for (final raw in list.whereType<Map>())
        SharedQueueEntry(
          index: (raw['i'] as num?)?.toInt() ?? -1,
          key: '${raw['k']}',
          title: '${raw['title'] ?? ''}',
          artist: '${raw['artist'] ?? ''}',
          durationMs: (raw['dur'] as num?)?.toInt() ?? 0,
          addedBy: raw['by'] is String ? raw['by'] as String : null,
        ),
    ];
    if (remoteQueue.value == null) {
      _log('got the host\'s queue (${items.length} songs)');
    }
    _helloTimer?.cancel();
    remoteQueue.value = SharedQueue(
      items: items,
      shuffle: m['shuffle'] == true,
    );
  }

  void _onArt(Map<String, dynamic> m) {
    final key = m['k'];
    final b = m['b'];
    if (key is! String || b is! String) return;
    try {
      remoteArt[key] = base64Decode(b);
    } catch (_) {
      return;
    }
    final q = remoteQueue.value;
    if (q != null) {
      remoteQueue.value = SharedQueue(items: q.items, shuffle: q.shuffle);
    }
  }

  /// Connected after a song was already playing: send that one now.
  void _onStatus() {
    if (link.status.value == LinkStatus.connected) {
      link.sendJson({'t': 'control', 'on': partnerCanControl.value});
      // The song already playing: she joins where you are (no waiting).
      if (_sentKey == null) {
        _hostSongChanged(handler.mediaItem.value, initial: true);
      }
    }
  }

  /// The key the partner knows a queue item by: the library id, or for a
  /// song the partner sent, 'f:' + its file name. null = can't be shared.
  static String? _keyOf(MediaItem? item) {
    final id = item?.extras?['songId'];
    if (id is int) return '$id';
    final sent = item?.extras?['jamPath'];
    if (sent is String) return 'f:${sent.split('/').last}';
    return null;
  }

  // ------------------------------------- host: start each song together
  //
  // When the song changes, the host's phone holds it near the start until
  // the partner has it ("ready": their own copy loaded, or the file
  // arrived), then both start at the same moment. At most 15 s, so a slow
  // network never stops the music for long. Old partners send "ready" too.

  int? _holdGen; // the song being held (its send generation)

  /// Host: true while the new song waits for the partner (shown as
  /// "Waiting for Souparna").
  final holding = ValueNotifier<bool>(false);
  Timer? _holdTimer;

  void _hold(int gen) {
    _holdTimer?.cancel();
    final p = handler.player;
    // Paused (and not already holding an earlier song): nothing to hold.
    // Already holding: keep holding, now for this song.
    if (!p.playing && _holdGen == null) return;
    // Out of touch: waiting could take long. Play on; they join in when
    // they're back.
    if (link.reconnecting.value) {
      _holdGen = null;
      if (holding.value) {
        holding.value = false;
        unawaited(p.play());
      }
      return;
    }
    _holdGen = gen;
    holding.value = true;
    _log('waiting for the partner before starting');
    unawaited(p.pause()); // the player itself: not a button press
    _holdTimer = Timer(const Duration(seconds: 15), () => _holdTimeUp(gen));
  }

  /// 15 s and she still doesn't have it. Nearly there (80 %+)? Give it up
  /// to 10 s more, once, so you still start together; else start now.
  void _holdTimeUp(int gen) {
    if (_holdGen != gen || _disposed) return;
    final progress = transfer.value ?? 0;
    if (progress >= 0.8) {
      _log(
        'partner nearly has it (${(progress * 100).round()} %): waiting a little longer',
      );
      _holdTimer = Timer(
        const Duration(seconds: 10),
        () => _releaseHold(gen, timedOut: true),
      );
      return;
    }
    _releaseHold(gen, timedOut: true);
  }

  void _onHostPlayPause(bool play) {
    if (_holdGen == null) return;
    _holdGen = null;
    holding.value = false;
    _holdTimer?.cancel();
    _log(
      play
          ? 'play pressed: not waiting for the partner'
          : 'pause pressed while waiting: staying paused',
    );
  }

  void _releaseHold(int gen, {bool timedOut = false}) {
    if (_holdGen != gen || _disposed) return;
    _holdGen = null;
    holding.value = false;
    _holdTimer?.cancel();
    _log(
      timedOut
          ? 'partner still getting the song: starting anyway'
          : 'partner is ready: starting together',
    );
    unawaited(handler.playHeld());
  }

  /// [initial]: the song already playing when the partner connects (they
  /// join where you are, nothing is held).
  /// The song behind a queue item: a library song, or a song the partner
  /// sent (they have it themselves, so they answer "have" and play their own
  /// copy). null = can't be shared.
  Song? _songFor(MediaItem item) {
    final id = item.extras?['songId'] as int?;
    final librarySong = id == null ? null : songById(id);
    if (librarySong != null) return librarySong;
    final sentPath = item.extras?['jamPath'];
    if (sentPath is String && File(sentPath).existsSync()) {
      return Song(
        id: -1,
        title: item.title,
        artist: item.artist ?? '',
        album: item.album ?? '',
        albumId: -1,
        duration: item.duration ?? Duration.zero,
        uri: item.id,
        path: sentPath,
        dateAdded: DateTime.now(),
      );
    }
    return null;
  }

  /// What's said about a song before its file: title, size, cover, lyrics.
  Future<Map<String, Object?>> _describe(Song song, String key) async {
    final size = await File(song.path).length();
    final art = song.id < 0 ? null : await ArtworkSource.load(song.id, 512);
    final dot = song.path.lastIndexOf('.');
    final ext = dot < 0 ? 'audio' : song.path.substring(dot + 1).toLowerCase();
    final lyrics = song.id < 0 ? null : await _readLyricsFile(song.path);
    return {
      'key': key,
      'title': song.title,
      'artist': song.artist,
      'dur': song.duration.inMilliseconds,
      'size': size,
      'ext': ext,
      // Small cover for her notification / lock screen.
      if (art != null && art.length < 100000) 'art': base64Encode(art),
      // The .ttml / .lrc next to the song, so her lyrics match yours.
      if (lyrics != null) 'lyrics': lyrics.text,
      if (lyrics != null) 'lyricsExt': lyrics.ext,
    };
  }

  // Files go one at a time (the song now, or the next one early): their
  // pieces must never mix on the way.
  Future<void> _lane = Future.value();
  Future<void> _oneAtATime(Future<void> Function() job) {
    final done = _lane.then((_) => job());
    _lane = done.catchError((Object _) {});
    return done;
  }

  Future<void> _hostSongChanged(MediaItem? item, {bool initial = false}) async {
    if (item == null || !link.isOpen || _disposed) return;
    final song = _songFor(item);
    if (song == null) return;
    final key = _keyOf(item)!;
    if (key == _sentKey) return;

    _sentKey = key;
    _partnerReady = false;
    sharedTitle.value = null;
    final gen = ++_sendGen;
    _log('host now playing "${song.title}"');
    if (!initial) {
      _hold(gen);
      // Tell her right away that the song changed, so her old song stops
      // now: the song itself may wait its turn behind a file on its way.
      link.sendJson({'t': 'wait', 'key': key});
    }
    // An older song still waiting for her "have / need" answer: stop
    // waiting now, so this song isn't held up behind it.
    final old = _answer;
    if (old != null && !old.isCompleted) old.complete(false);
    if (key == _preKey) {
      // This very song was sent early (or is on its way): let that finish;
      // she plays that copy as soon as it's complete.
      _log('"${song.title}" was sent early: using that');
    } else {
      // A different next song on its way early: stop it; this one first.
      _preGen++;
      final pre = _preAnswer;
      if (pre != null && !pre.isCompleted) pre.complete(false);
    }
    _preKey = null;

    try {
      await _oneAtATime(() => _sendSong(song, key, gen));
    } catch (e) {
      _log('sending the song failed: $e');
    }
  }

  Future<void> _sendSong(Song song, String key, int gen) async {
    if (gen != _sendGen || _disposed || !link.isOpen) return;
    final file = File(song.path);
    final described = await _describe(song, key);
    final size = described['size'] as int;
    if (gen != _sendGen || _disposed) return;
    link.sendJson({
      't': 'song',
      ...described,
      // v2: wait for "have" / "need" before sending the file.
      'v': 2,
    });

    // Does the partner already have it? (An older Ripple doesn't answer:
    // after 5 s we just send the file, like before.)
    final answer = _answer = Completer<bool>();
    final has = await answer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => false,
    );
    if (gen != _sendGen || _disposed) return;
    if (has) {
      _log('partner has "${song.title}", not sending it');
      return; // they play their own copy and say "ready"
    }
    transfer.value = 0;
    _log('sending "${song.title}" (${_mb(size)})');
    final clock = Stopwatch()..start();

    final raf = await file.open();
    try {
      var sent = 0;
      while (sent < size) {
        if (gen != _sendGen || _disposed) return; // a newer song took over
        final bytes = await raf.read(_chunk);
        if (bytes.isEmpty) break;
        if (!await link.sendBinary(bytes, maxQueued: _maxQueued)) return;
        sent += bytes.length;
        transfer.value = sent / size;
      }
    } finally {
      await raf.close();
    }
    if (gen != _sendGen || _disposed) return;
    link.sendJson({'t': 'eof', 'key': key});
    _log('sent "${song.title}" in ${clock.elapsed.inSeconds} s');
  }

  // ------------------------------------------ host: the next song, early
  //
  // Once she has the song now, the next one in Up Next is sent quietly
  // ("pre"), so when it starts she already has it and both begin at once.
  // Only for a partner that said hello (v3). If the next song changes, the
  // early one is stopped ("preAbort") and the new next one goes instead.

  String? _preKey; // the next song sent (or being sent) early
  int _preGen = 0;
  Completer<bool>? _preAnswer;
  Timer? _preTimer;

  void _nextMayHaveChanged() {
    _preTimer?.cancel();
    _preTimer = Timer(
      const Duration(milliseconds: 800),
      () => unawaited(_sendNextEarly()),
    );
  }

  Future<void> _sendNextEarly() async {
    if (!link.isHost ||
        _disposed ||
        !link.isOpen ||
        !_partnerHasQueue ||
        !_partnerReady) {
      return;
    }
    final next = handler.upNext().firstOrNull?.item;
    final key = _keyOf(next);
    if (key == _preKey) return; // already sent (or on its way)
    final pg = ++_preGen; // stops one on its way for an older next song
    _preKey = null;
    if (next == null || key == null || key == _sentKey) return;
    final song = _songFor(next);
    if (song == null) return;
    _preKey = key;
    try {
      await _oneAtATime(() => _sendEarly(song, key, pg));
    } catch (e) {
      _log('sending the next song early failed: $e');
    }
  }

  Future<void> _sendEarly(Song song, String key, int pg) async {
    if (pg != _preGen || _disposed || !link.isOpen) return;
    final described = await _describe(song, key);
    final size = described['size'] as int;
    if (pg != _preGen || _disposed) return;
    final answer = _preAnswer = Completer<bool>();
    link.sendJson({'t': 'pre', ...described});
    final has = await answer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () => true,
    );
    if (has) {
      _log('partner has the next song "${song.title}" already');
      return;
    }
    if (pg != _preGen || _disposed) {
      link.sendJson({'t': 'preAbort', 'key': key});
      return;
    }
    _log('sending the next song "${song.title}" early (${_mb(size)})');
    final clock = Stopwatch()..start();
    var sent = 0;
    final raf = await File(song.path).open();
    try {
      while (true) {
        if (pg != _preGen || _disposed || !link.isOpen) {
          if (link.isOpen) link.sendJson({'t': 'preAbort', 'key': key});
          _log('stopped sending "${song.title}" early (the next song changed)');
          return;
        }
        final bytes = await raf.read(_chunk);
        if (bytes.isEmpty) break;
        if (!await link.sendBinary(bytes, maxQueued: _maxQueued)) return;
        sent += bytes.length;
        // Became the song now while on its way: show how far it is.
        if (_sentKey == key && size > 0) transfer.value = sent / size;
      }
    } finally {
      await raf.close();
    }
    if (_sentKey == key) transfer.value = null;
    link.sendJson({'t': 'preEof', 'key': key});
    _log(
      'sent the next song "${song.title}" early in ${clock.elapsed.inSeconds} s',
    );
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
    if (_disposed || !link.isOpen || !_partnerReady || _sentKey == null) return;
    // Still sending the next song.
    if (_keyOf(handler.mediaItem.value) != _sentKey) return;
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
      // v3: the host's shuffle and repeat, for her buttons.
      'shuf': p.shuffleModeEnabled,
      'rep': p.loopMode.name, // off / one / all
    });
  }

  // ============================================================= PARTNER

  IOSink? _sink;
  String? _rxKey;
  String? _rxPath;
  Map<String, dynamic>? _rxMeta;
  int _rxSize = 0;
  int _rxGot = 0;
  String? _loadedKey;

  void _onJson(Map<String, dynamic> m) {
    switch (m['t']) {
      // partner side
      case 'song':
        _rxStart(m);
      case 'eof':
        _rxDone(m['key'] as String?);
      case 'state':
        _applyState(m);
      // host side
      case 'ready':
        if (link.isHost && m['key'] == _sentKey) {
          _partnerReady = true;
          transfer.value = null;
          sharedTitle.value = handler.mediaItem.value?.title;
          _releaseHold(_sendGen); // held for her: start both now
          _sendState();
          _nextMayHaveChanged(); // she has this one: send the next early
        }
      case 'preHave':
      case 'preNeed':
        final pre = _preAnswer;
        if (link.isHost &&
            pre != null &&
            !pre.isCompleted &&
            m['key'] == _preKey) {
          pre.complete(m['t'] == 'preHave');
        }
      // partner side: the next song, early
      case 'wait':
        if (!link.isHost) _onWait('${m['key']}');
      case 'pre':
        if (!link.isHost) _preStart(m);
      case 'preEof':
        if (!link.isHost) unawaited(_preDone('${m['key']}'));
      case 'preAbort':
        if (!link.isHost) _preDrop('${m['key']}');
      case 'have':
      case 'need':
        final answer = _answer;
        if (link.isHost &&
            m['key'] == _sentKey &&
            answer != null &&
            !answer.isCompleted) {
          answer.complete(m['t'] == 'have');
        }
      case 'gap':
        if (link.isHost) _heardGap((m['ms'] as num?)?.toInt(), m['off']);
      case 'cmd':
        if (link.isHost && partnerCanControl.value) _runCommand(m);
      case 'control':
        if (!link.isHost) partnerCanControl.value = m['on'] == true;
      case 'queue':
        if (!link.isHost) _onQueue(m);
      case 'art':
        if (!link.isHost) _onArt(m);
      case 'qcmd':
        if (link.isHost) _runQueueCommand(m);
      // The partner adds a song to the host's Up Next
      case 'add':
        if (link.isHost) _qStart(m);
      case 'addEof':
        if (link.isHost) unawaited(_qDone(m));
      case 'addHave':
      case 'addNeed':
      case 'addNo':
        final answer = _addAnswer;
        // (A late answer about an earlier song isn't about this one.)
        final id = m['id'];
        if (!link.isHost &&
            answer != null &&
            !answer.isCompleted &&
            (id == null || id == _addId)) {
          answer.complete('${m['t']}');
        }
      case 'hello':
        if (link.isHost && ((m['v'] as num?)?.toInt() ?? 0) >= 3) {
          _log('the partner said hello (v${m['v']})');
          _partnerHasQueue = true;
          _artSent.clear();
          _lastQueue = null; // send it even if unchanged
          unawaited(_sendQueue());
        }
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
      case 'shuffleOn':
      case 'shuffleOff':
        handler.setShuffleMode(
          m['a'] == 'shuffleOn'
              ? AudioServiceShuffleMode.all
              : AudioServiceShuffleMode.none,
        );
      case 'repeat_none':
        handler.setRepeatMode(AudioServiceRepeatMode.none);
      case 'repeat_one':
        handler.setRepeatMode(AudioServiceRepeatMode.one);
      case 'repeat_all':
        handler.setRepeatMode(AudioServiceRepeatMode.all);
    }
  }

  /// A new song is coming. Must be synchronous: its first pieces arrive
  /// right behind this message.
  void _rxStart(Map<String, dynamic> m) {
    _sink?.close();
    _sink = null;
    final key = '${m['key']}';
    // A new song: stop the old one now (don't play on, or sit at its end,
    // while the new one loads). The host's state starts the new one.
    if (key != _loadedKey && handler.player.playing) {
      unawaited(handler.player.pause()); // the player itself: not a button
      unawaited(_setSpeed(1.0));
    }
    final ext = '${m['ext'] ?? 'audio'}';
    _rxKey = key;
    _rxMeta = m;

    // Sent early, and fully here? Play it: nothing more to download.
    final early = _preReady;
    if (early != null && early.key == key) {
      _preReady = null; // it's the song now (kept as that from here on)
      link.sendJson({'t': 'have', 'key': key});
      _log('host plays "${m['title']}": already here (sent early)');
      unawaited(_playEarlyCopy(key, early.path, m));
      return;
    }

    // Already in your library? Play your own copy: no download.
    final mine = findLocal(
      '${m['title'] ?? ''}',
      '${m['artist'] ?? ''}',
      (m['dur'] as num?)?.toInt() ?? 0,
    );
    if (mine != null && File(mine.path).existsSync()) {
      link.sendJson({'t': 'have', 'key': key});
      _log('host plays "${m['title']}": playing my own copy');
      unawaited(_playOwnCopy(key, mine, m));
      return; // (an older host may still send pieces: they're ignored)
    }
    if (m['v'] == 2) link.sendJson({'t': 'need', 'key': key});

    _rxSize = (m['size'] as num?)?.toInt() ?? 0;
    _rxGot = 0;
    _log('host plays "${m['title']}": getting it (${_mb(_rxSize)})');
    _rxClock = Stopwatch()..start();
    _rxPath = '${_dir.path}/song_$key.$ext';
    _sink = File(_rxPath!).openWrite();
    transfer.value = 0;
    sharedTitle.value = null;
  }

  void _onBinary(Uint8List bytes) {
    // Host: pieces of a song the partner is adding (the host never gets
    // any other file).
    if (link.isHost) {
      _qSink?.add(bytes);
      return;
    }
    final sink = _sink;
    if (sink == null) {
      final pre = _preSink; // the next song, early
      if (pre == null) return;
      pre.add(bytes);
      _preRxGot += bytes.length;
      // The host already moved to it: show her how far it is.
      if (_preRxKey == _waitKey && _preRxSize > 0) {
        transfer.value = (_preRxGot / _preRxSize).clamp(0.0, 1.0);
      }
      return;
    }
    sink.add(bytes);
    _rxGot += bytes.length;
    if (_rxSize > 0) transfer.value = (_rxGot / _rxSize).clamp(0.0, 1.0);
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

      // Lyrics that came with it: saved as song_<key>.ttml / .lrc, right
      // next to the song, where the lyrics screen looks for them.
      final lyrics = meta['lyrics'];
      final lyricsExt = meta['lyricsExt'];
      if (lyrics is String && (lyricsExt == 'ttml' || lyricsExt == 'lrc')) {
        await File('${_dir.path}/song_$key.$lyricsExt').writeAsString(lyrics);
      }

      final artUri = await _saveArt(key, meta);
      if (_disposed || key != _rxKey) return; // a newer song is arriving

      await handler.loadRemote(
        path: path,
        title: '${meta['title'] ?? 'Song'}',
        artist: '${meta['artist'] ?? ''}',
        duration: Duration(milliseconds: (meta['dur'] as num?)?.toInt() ?? 0),
        artUri: artUri,
      );
      _loadedKey = key;
      transfer.value = null;
      sharedTitle.value = '${meta['title'] ?? 'Song'}';
      link.sendJson({'t': 'ready', 'key': key});
      unawaited(_deleteFiles(keep: key));
    } catch (e) {
      _log('receiving the song failed: $e');
    }
  }

  // --------------------------------------- partner: the next song, early

  IOSink? _preSink;
  String? _preRxKey;
  String? _preRxPath;
  int _preRxSize = 0;
  int _preRxGot = 0;
  String? _waitKey; // the song the host just moved to

  /// The host moved to another song (it follows in a moment): stop the old
  /// one now. If it's the song on its way early, show how far it is.
  void _onWait(String key) {
    _waitKey = key;
    if (key != _loadedKey && handler.player.playing) {
      unawaited(handler.player.pause()); // the player itself: not a button
      unawaited(_setSpeed(1.0));
    }
    if (key == _preRxKey && _preRxSize > 0) {
      transfer.value = (_preRxGot / _preRxSize).clamp(0.0, 1.0);
    }
  }

  ({String key, String path})? _preReady; // fully arrived early

  /// The host is sending its next song early. Synchronous, like _rxStart:
  /// its pieces arrive right behind this message.
  void _preStart(Map<String, dynamic> m) {
    _preDrop(_preRxKey); // a half-sent earlier one
    final key = '${m['key']}';
    final mine = findLocal(
      '${m['title'] ?? ''}',
      '${m['artist'] ?? ''}',
      (m['dur'] as num?)?.toInt() ?? 0,
    );
    if ((mine != null && File(mine.path).existsSync()) ||
        _preReady?.key == key) {
      link.sendJson({'t': 'preHave', 'key': key});
      return;
    }
    link.sendJson({'t': 'preNeed', 'key': key});
    final ext = '${m['ext'] ?? 'audio'}';
    _preRxSize = (m['size'] as num?)?.toInt() ?? 0;
    _preRxGot = 0;
    _preRxKey = key;
    _preRxPath = '${_dir.path}/pre_$key.$ext';
    _preSink = File(_preRxPath!).openWrite();
    _log(
      'getting the next song "${m['title']}" early (${_mb((m['size'] as num?)?.toInt() ?? 0)})',
    );
  }

  Future<void> _preDone(String key) async {
    final sink = _preSink;
    final path = _preRxPath;
    if (sink == null || path == null || key != _preRxKey) return;
    _preSink = null;
    _preRxKey = null;
    _preRxPath = null;
    // Ready right away (the host may start it this very moment); the file
    // is finished writing before it's played (see [_playEarlyCopy]).
    final old = _preReady;
    _preReady = (key: key, path: path);
    _preWritten = () async {
      try {
        await sink.flush();
        await sink.close();
      } catch (e) {
        _log('saving the next song failed: $e');
      }
    }();
    _log('the next song is here early');
    if (old != null && old.path != path) {
      try {
        await File(old.path).delete();
      } catch (_) {}
    }
  }

  Future<void>? _preWritten;

  /// A half-sent early song that isn't needed any more.
  void _preDrop(String? key) {
    if (key == null || key != _preRxKey) return;
    final sink = _preSink;
    final path = _preRxPath;
    _preSink = null;
    _preRxKey = null;
    _preRxPath = null;
    unawaited(() async {
      try {
        await sink?.close();
        if (path != null) await File(path).delete();
      } catch (_) {}
    }());
  }

  /// The song now is the one sent early: load it straight away.
  Future<void> _playEarlyCopy(
    String key,
    String path,
    Map<String, dynamic> meta,
  ) async {
    try {
      await _preWritten; // finished writing
      final lyrics = meta['lyrics'];
      final lyricsExt = meta['lyricsExt'];
      if (lyrics is String && (lyricsExt == 'ttml' || lyricsExt == 'lrc')) {
        await File('${_dir.path}/song_$key.$lyricsExt').writeAsString(lyrics);
      }
      final artUri = await _saveArt(key, meta);
      if (_disposed || key != _rxKey) return;
      await handler.loadRemote(
        path: path,
        title: '${meta['title'] ?? 'Song'}',
        artist: '${meta['artist'] ?? ''}',
        duration: Duration(milliseconds: (meta['dur'] as num?)?.toInt() ?? 0),
        artUri: artUri,
      );
      _loadedKey = key;
      transfer.value = null;
      sharedTitle.value = '${meta['title'] ?? 'Song'}';
      link.sendJson({'t': 'ready', 'key': key});
      unawaited(_deleteFiles(keep: key));
    } catch (e) {
      _log('playing the early copy failed: $e');
    }
  }

  /// The partner already had the song: load it from their own library.
  Future<void> _playOwnCopy(
    String key,
    Song mine,
    Map<String, dynamic> meta,
  ) async {
    try {
      final artUri = await _saveArt(key, meta);
      if (_disposed || key != _rxKey) return;
      await handler.loadRemote(
        path: mine.path,
        title: '${meta['title'] ?? mine.title}',
        artist: '${meta['artist'] ?? mine.artist}',
        duration: mine.duration,
        artUri: artUri,
      );
      _loadedKey = key;
      transfer.value = null;
      sharedTitle.value = '${meta['title'] ?? mine.title}';
      link.sendJson({'t': 'ready', 'key': key});
      unawaited(_deleteFiles(keep: key));
    } catch (e) {
      _log('playing your own copy failed: $e');
    }
  }

  /// The small cover that came with the song, saved for the notification.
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
    // The host's shuffle / repeat, for the buttons (v3 hosts send them).
    final shuf = m['shuf'];
    if (shuf is bool) {
      handler.setHostModes((
        shuffle: shuf,
        repeat: switch (m['rep']) {
          'one' => AudioServiceRepeatMode.one,
          'all' => AudioServiceRepeatMode.all,
          _ => AudioServiceRepeatMode.none,
        },
      ));
    }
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
  DateTime _lastSyncLog = DateTime(0);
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

  // ================================================================ shared

  Future<void> _deleteFiles({String? keep}) async {
    try {
      await for (final f in _dir.list()) {
        final name = f.uri.pathSegments.last;
        if (keep != null && name.contains('_$keep.')) continue;
        // The next song, early: arriving or arrived.
        if (f.path == _preRxPath || f.path == _preReady?.path) continue;
        if (f is File && f.path != _rxPath) await f.delete();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    _catchUp?.cancel();
    handler.stoppedHere.removeListener(_onStoppedHere);
    if (handler.remote == _forwardToHost) {
      handler.remote = null;
      handler.setHostModes(null); // her own buttons again
    }
    final ownLoop = _ownLoop;
    if (ownLoop != null) {
      try {
        await handler.player.setLoopMode(ownLoop);
      } catch (_) {}
    }
    if (handler.onPlayPause == _onHostPlayPause) handler.onPlayPause = null;
    // Leaving while holding a song for her: carry on playing.
    _holdTimer?.cancel();
    if (_holdGen != null) {
      _holdGen = null;
      holding.value = false;
      unawaited(handler.player.play());
    }
    try {
      await handler.player.setSpeed(1.0);
    } catch (_) {}
    _heartbeat?.cancel();
    _queueTimer?.cancel();
    _helloTimer?.cancel();
    link.status.removeListener(_onStatus);
    link.status.removeListener(_onPartnerStatus);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    link.onJson = null;
    link.onBinary = null;
    await _sink?.close();
    _sink = null;
    await _qSink?.close();
    _qSink = null;
    await _preSink?.close();
    _preSink = null;
    _preTimer?.cancel();
  }
}
