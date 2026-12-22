import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../library/data/artwork_source.dart';
import '../../library/data/song.dart';
import '../../player/audio_handler.dart';
import 'peer_link.dart';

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
class SyncEngine {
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
  final partnerCanControl = ValueNotifier<bool>(true);

  static const _chunk = 32 * 1024;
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
      _startHost();
    } else {
      // Her buttons (app, notification, headphones) go to the host.
      handler.remote = _forwardToHost;
    }
  }

  /// Partner: send a button press to the host. false = not sent, so the
  /// handler does it locally (not connected yet, or not allowed).
  bool _forwardToHost(String action, Duration? position) {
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
    _subs.add(
      handler.player.positionDiscontinuityStream.listen((_) => _sendState()),
    );
    _heartbeat = Timer.periodic(
      const Duration(seconds: 2),
      (_) => _sendState(),
    );
    link.status.addListener(_onStatus);
  }

  /// Connected after a song was already playing: send that one now.
  void _onStatus() {
    if (link.status.value == LinkStatus.connected) {
      link.sendJson({'t': 'control', 'on': partnerCanControl.value});
      if (_sentKey == null) _hostSongChanged(handler.mediaItem.value);
    }
  }

  Future<void> _hostSongChanged(MediaItem? item) async {
    if (item == null || !link.isOpen || _disposed) return;
    final id = item.extras?['songId'] as int?;
    final song = id == null ? null : songById(id);
    if (song == null) return;
    final key = '${song.id}';
    if (key == _sentKey) return;

    _sentKey = key;
    _partnerReady = false;
    sharedTitle.value = null;
    final gen = ++_sendGen;

    try {
      final file = File(song.path);
      final size = await file.length();
      final art = await ArtworkSource.load(song.id, 512);
      final dot = song.path.lastIndexOf('.');
      final ext = dot < 0
          ? 'audio'
          : song.path.substring(dot + 1).toLowerCase();
      final lyrics = await _readLyricsFile(song.path);

      link.sendJson({
        't': 'song',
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
        debugPrint('Together: partner has "${song.title}", not sending it');
        return; // they play their own copy and say "ready"
      }
      transfer.value = 0;

      final raf = await file.open();
      try {
        var sent = 0;
        while (sent < size) {
          if (gen != _sendGen || _disposed) return; // a newer song took over
          final bytes = await raf.read(_chunk);
          if (bytes.isEmpty) break;
          if (!await link.sendBinary(bytes)) return;
          sent += bytes.length;
          transfer.value = sent / size;
        }
      } finally {
        await raf.close();
      }
      if (gen != _sendGen || _disposed) return;
      link.sendJson({'t': 'eof', 'key': key});
    } catch (e) {
      debugPrint('Together: sending the song failed: $e');
    }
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
  void _sendState() {
    if (_disposed || !link.isOpen || !_partnerReady || _sentKey == null) return;
    final current = handler.mediaItem.value?.extras?['songId'];
    if ('$current' != _sentKey) return; // still sending the next song
    final p = handler.player;
    link.sendJson({
      't': 'state',
      'key': _sentKey,
      'pos': p.position.inMilliseconds,
      'playing': p.playing,
      'at': DateTime.now().millisecondsSinceEpoch,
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
  DateTime _lastFix = DateTime(0);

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
          _sendState();
        }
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
        if (link.isHost) gapMs.value = (m['ms'] as num?)?.toInt();
      case 'cmd':
        if (link.isHost && partnerCanControl.value) _runCommand(m);
      case 'control':
        if (!link.isHost) partnerCanControl.value = m['on'] == true;
    }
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
  void _rxStart(Map<String, dynamic> m) {
    _sink?.close();
    _sink = null;
    final key = '${m['key']}';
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
      unawaited(_playOwnCopy(key, mine, m));
      return; // (an older host may still send pieces: they're ignored)
    }
    if (m['v'] == 2) link.sendJson({'t': 'need', 'key': key});

    _rxSize = (m['size'] as num?)?.toInt() ?? 0;
    _rxGot = 0;
    _rxPath = '${_dir.path}/song_$key.$ext';
    _sink = File(_rxPath!).openWrite();
    transfer.value = 0;
    sharedTitle.value = null;
  }

  void _onBinary(Uint8List bytes) {
    final sink = _sink;
    if (sink == null) return;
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
      debugPrint('Together: receiving the song failed: $e');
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
      debugPrint('Together: playing your own copy failed: $e');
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
    if (link.isHost || m['key'] != _loadedKey || _disposed) return;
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
      _gaps.clear();
      gapMs.value = 0;
      link.sendJson({'t': 'gap', 'ms': 0});
      return;
    }

    if (!p.playing) {
      // Start a little ahead: seeking and starting take ~150 ms.
      await _setSpeed(1.0);
      await p.seek(Duration(milliseconds: target + _startLeadMs));
      unawaited(p.play()); // completes only when playback stops
      _lastFix = DateTime.now();
      _gaps.clear();
      return;
    }

    // Right after a seek the position reading is unreliable: skip it.
    if (DateTime.now().difference(_lastFix) <
        const Duration(milliseconds: 1500)) {
      return;
    }

    // Median of the last 3 readings, so one noisy reading changes nothing.
    _gaps.add(p.position.inMilliseconds - target);
    if (_gaps.length > 3) _gaps.removeAt(0);
    final sorted = [..._gaps]..sort();
    final gap = sorted[sorted.length ~/ 2];
    gapMs.value = gap;
    link.sendJson({'t': 'gap', 'ms': gap});

    if (gap.abs() > 800) {
      // Way off (her phone was busy, a hiccup…): jump once.
      _lastFix = DateTime.now();
      _gaps.clear();
      await _setSpeed(1.0);
      await p.seek(Duration(milliseconds: target + 60));
    } else if (gap.abs() > 30) {
      // Ahead (gap > 0) → a little slower; behind → a little faster.
      // 120 ms off → 4 %, which closes the gap in ~3 s without a sound.
      await _setSpeed(1.0 - (gap / 3000).clamp(-0.04, 0.04));
    } else {
      await _setSpeed(1.0);
    }
  }

  final _gaps = <int>[];
  double _speed = 1.0;

  Future<void> _setSpeed(double speed) async {
    if ((speed - _speed).abs() < 0.002) return;
    _speed = speed;
    await handler.player.setSpeed(speed);
  }

  // ================================================================ shared

  Future<void> _deleteFiles({String? keep}) async {
    try {
      await for (final f in _dir.list()) {
        final name = f.uri.pathSegments.last;
        if (keep != null && name.contains('_$keep.')) continue;
        if (f is File && f.path != _rxPath) await f.delete();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _disposed = true;
    if (handler.remote == _forwardToHost) handler.remote = null;
    try {
      await handler.player.setSpeed(1.0);
    } catch (_) {}
    _heartbeat?.cancel();
    link.status.removeListener(_onStatus);
    for (final s in _subs) {
      await s.cancel();
    }
    _subs.clear();
    link.onJson = null;
    link.onBinary = null;
    await _sink?.close();
    _sink = null;
  }
}
