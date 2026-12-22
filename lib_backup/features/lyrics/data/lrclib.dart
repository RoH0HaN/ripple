import 'dart:convert';

import 'package:http/http.dart' as http;

const _headers = {'User-Agent': 'Ripple (https://github.com/RoH0HaN/ripple)'};
const _timeout = Duration(seconds: 10);

final _brackets = RegExp(r'[\(\[\{【][^\)\]\}】]*[\)\]\}】]');
final _junkWords = RegExp(
  r'\b(official|full|best|lyrical|lyrics?|video|audio|song|hd|4k|hq|mv|remaster(ed)?|version)\b',
  caseSensitive: false,
);
final _channelLike = RegExp(
  r'(vevo|- topic|music|records|series|films|entertainment|official)',
  caseSensitive: false,
);

/// Turns messy downloaded tags into a likely (title, artist).
/// "A.R. Rahman - Hosanna Best Video | Movie" + "SonyMusicIndiaVEVO"
///   → (title: "Hosanna", artist: "A.R. Rahman")
({String title, String? artist}) guessTrack(String rawTitle, String rawArtist) {
  String? artist =
      (rawArtist == 'Unknown artist' || _channelLike.hasMatch(rawArtist))
      ? null
      : rawArtist;

  var t = rawTitle.replaceAll(_brackets, ' ');
  t = t.split(RegExp(r'\s*[|｜]\s*')).first; // drop "| Movie name" etc.

  // "Artist - Title"
  final dash = RegExp(r'\s[-–—]\s').firstMatch(t);
  if (dash != null) {
    final left = t.substring(0, dash.start).trim();
    final right = t.substring(dash.end).trim();
    if (artist == null || left.toLowerCase().contains(artist.toLowerCase())) {
      artist ??= left;
      t = right;
    }
  }

  t = t.replaceAll(_junkWords, ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  return (title: t.isEmpty ? rawTitle : t, artist: artist);
}

/// Synced LRC if found with a matching length, else plain lyrics of the
/// same song, else ''. Throws on network problems.
Future<String> fetchFromLrclib({
  required String title,
  required String artist,
  required String album,
  required Duration duration,
}) async {
  final g = guessTrack(title, artist);
  final secs = duration.inSeconds;

  // 1. Exact match (works when tags are clean)
  if (g.artist != null) {
    final r = await _get('/api/get', {
      'track_name': g.title,
      'artist_name': g.artist!,
      if (album != 'Unknown album') 'album_name': album,
      'duration': '$secs',
    });
    if (r is Map) {
      final text = _synced(r) ?? _plain(r);
      if (text != null) return text;
    }
  }

  // 2. Searches, most specific first
  final searches = [
    if (g.artist != null) {'track_name': g.title, 'artist_name': g.artist!},
    if (g.artist != null) {'q': '${g.artist} ${g.title}'},
    {'q': g.title},
  ];

  Map? sameSongOtherLength;
  for (final params in searches) {
    final results = await _get('/api/search', params);
    if (results is! List) continue;
    for (final m in results.whereType<Map>()) {
      if (!_nameMatches(m, g.title)) continue;
      final d = (m['duration'] as num?)?.toDouble() ?? -100;
      final synced = _synced(m);
      if (synced != null && (d - secs).abs() <= 3) return synced;
      if (_plain(m) != null) sameSongOtherLength ??= m;
    }
  }

  // 3. Right song, different length (e.g. a video rip) → words only, no timing
  return sameSongOtherLength == null ? '' : _plain(sameSongOtherLength)!;
}

Future<Object?> _get(String path, Map<String, String> params) async {
  final r = await http
      .get(Uri.https('lrclib.net', path, params), headers: _headers)
      .timeout(_timeout);
  if (r.statusCode != 200) return null;
  return jsonDecode(r.body);
}

String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
String? _synced(Map m) => _text(m['syncedLyrics']);
String? _plain(Map m) => _text(m['plainLyrics']);

bool _nameMatches(Map m, String title) {
  final a = ((m['trackName'] as String?) ?? '').toLowerCase().trim();
  final b = title.toLowerCase().trim();
  return a.isNotEmpty && b.isNotEmpty && (a.contains(b) || b.contains(a));
}
