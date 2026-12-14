/// One word with its own timing (karaoke-style lyrics).
class LyricWord {
  const LyricWord({required this.start, this.end, required this.text});
  final Duration start;
  final Duration? end;
  final String text; // includes its trailing space, if any
}

/// One line of lyrics. [words] is empty for line-by-line lyrics.
class LyricLine {
  const LyricLine({
    required this.time,
    this.end,
    required this.text,
    this.words = const [],
  });
  final Duration time;
  final Duration? end; // known for .ttml, unknown (null) for .lrc
  final String text; // '' = instrumental gap
  final List<LyricWord> words;
}

/// A song's lyrics, already sorted by time.
class Lyrics {
  const Lyrics({
    required this.lines,
    required this.synced,
    required this.source,
  });

  final List<LyricLine> lines;
  final bool synced; // false → plain text, no timing
  final String source; // 'ttml', 'lrc' or 'lrclib'

  bool get wordSynced => lines.any((l) => l.words.isNotEmpty);

  /// Index of the line playing at [position], or -1 before the first line.
  int indexAt(Duration position) {
    if (!synced) return -1;
    var lo = 0, hi = lines.length - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (lines[mid].time <= position) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    return found;
  }
}
