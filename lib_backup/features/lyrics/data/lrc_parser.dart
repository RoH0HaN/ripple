import 'dart:convert';

import 'lyrics.dart';

// [01:23.45]  [01:23:45]  [1:23]
final _timeTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');
// <01:23.45>  word timing inside a line
final _wordTag = RegExp(r'<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>');
// [ar:Artist]  [offset:+200]
final _metaTag = RegExp(r'^\[([a-zA-Z#]+):(.*)\]$');

Duration _time(String min, String sec, String? frac) {
  var ms = 0;
  if (frac != null) {
    ms = switch (frac.length) {
      1 => int.parse(frac) * 100, // .4   → 400 ms
      2 => int.parse(frac) * 10, //  .45  → 450 ms
      _ => int.parse(frac.substring(0, 3)), // .456 → 456 ms
    };
  }
  return Duration(
    minutes: int.parse(min),
    seconds: int.parse(sec),
    milliseconds: ms,
  );
}

/// Parses LRC text. Returns null if there is nothing usable in it.
Lyrics? parseLrc(String content, {String source = 'lrc'}) {
  var offset = Duration.zero; // positive offset = show lyrics earlier
  Duration shift(Duration t) {
    final d = t - offset;
    return d.isNegative ? Duration.zero : d;
  }

  final timed = <LyricLine>[];
  final plain = <String>[];

  for (final raw in const LineSplitter().convert(content)) {
    final line = raw.trim();
    if (line.isEmpty) continue;

    // Metadata line like [ar:...] or [offset:...]
    final meta = _metaTag.firstMatch(line);
    if (meta != null && _timeTag.matchAsPrefix(line) == null) {
      if (meta[1]!.toLowerCase() == 'offset') {
        final v = int.tryParse(meta[2]!.trim());
        if (v != null) offset = Duration(milliseconds: v);
      }
      continue;
    }

    // Read every leading [mm:ss.xx] (one line can be used at several times)
    final stamps = <Duration>[];
    var rest = line;
    while (true) {
      final m = _timeTag.matchAsPrefix(rest);
      if (m == null) break;
      stamps.add(_time(m[1]!, m[2]!, m[3]));
      rest = rest.substring(m.end).trimLeft();
    }

    if (stamps.isEmpty) {
      plain.add(line);
      continue;
    }

    final words = _words(rest, shift);
    final text = rest
        .replaceAll(_wordTag, '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    for (final t in stamps) {
      timed.add(LyricLine(time: shift(t), text: text, words: words));
    }
  }

  if (timed.isNotEmpty) {
    timed.sort((a, b) => a.time.compareTo(b.time));
    return Lyrics(lines: timed, synced: true, source: source);
  }
  if (plain.isNotEmpty) {
    return Lyrics(
      lines: [for (final p in plain) LyricLine(time: Duration.zero, text: p)],
      synced: false,
      source: source,
    );
  }
  return null;
}

/// "<00:12.10>Hum <00:12.50>to <00:12.90>deewane" → three timed words.
List<LyricWord> _words(String s, Duration Function(Duration) shift) {
  final tags = _wordTag.allMatches(s).toList();
  if (tags.isEmpty) return const [];
  final out = <LyricWord>[];
  for (var i = 0; i < tags.length; i++) {
    final end = i + 1 < tags.length ? tags[i + 1].start : s.length;
    final text = s.substring(tags[i].end, end);
    if (text.trim().isEmpty) continue; // closing tag at line end
    out.add(
      LyricWord(
        start: shift(_time(tags[i][1]!, tags[i][2]!, tags[i][3])),
        text: text,
      ),
    );
  }
  return out;
}
