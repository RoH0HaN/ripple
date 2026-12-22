import 'package:xml/xml.dart';

import 'lyrics.dart';

/// "27.071" · "1:00.415" · "1:02:03.5" · "12.5s" → Duration
Duration? _time(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final parts = raw.trim().replaceAll('s', '').split(':');
  final seconds = double.tryParse(parts.last);
  if (seconds == null) return null;
  var total = seconds;
  if (parts.length >= 2) {
    total += (int.tryParse(parts[parts.length - 2]) ?? 0) * 60;
  }
  if (parts.length >= 3) {
    total += (int.tryParse(parts[parts.length - 3]) ?? 0) * 3600;
  }
  return Duration(milliseconds: (total * 1000).round());
}

/// Parses Apple-style TTML (line- or word-timed). Returns null if unusable.
Lyrics? parseTtml(String content) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(content);
  } catch (_) {
    return null; // broken file → fall back to .lrc
  }

  final lines = <LyricLine>[];

  for (final p in doc.findAllElements('p')) {
    final begin = _time(p.getAttribute('begin'));
    if (begin == null) continue;

    final text = StringBuffer();
    final words = <({Duration start, Duration? end, StringBuffer text})>[];

    for (final node in p.children) {
      if (node is XmlElement) {
        // Skip background vocals and translations (ttm:role="x-bg" etc.)
        if (node.attributes.any((a) => a.name.local == 'role')) continue;
        final value = node.innerText;
        text.write(value);
        final start = _time(node.getAttribute('begin'));
        if (start != null && value.trim().isNotEmpty) {
          words.add((
            start: start,
            end: _time(node.getAttribute('end')),
            text: StringBuffer(value),
          ));
        }
      } else if (node is XmlText) {
        text.write(node.value);
        if (words.isNotEmpty) {
          words.last.text.write(node.value); // the space after a word
        }
      }
    }

    lines.add(
      LyricLine(
        time: begin,
        end: _time(p.getAttribute('end')),
        text: text.toString().replaceAll(RegExp(r'\s+'), ' ').trim(),
        words: [
          for (final w in words)
            LyricWord(start: w.start, end: w.end, text: w.text.toString()),
        ],
      ),
    );
  }

  if (lines.isEmpty) return null;
  lines.sort((a, b) => a.time.compareTo(b.time));
  return Lyrics(lines: lines, synced: true, source: 'ttml');
}
