/// A–Z order for song titles, and the letters of the library's fast
/// scroller. Plain Dart (no Flutter), so it's easy to test.
library;

import 'dart:math' as math;

/// The fast scroller's letters. '#' = everything that doesn't start with
/// A–Z: numbers, symbols, other scripts. It comes last, like on iOS.
const indexLetters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ#';

/// Accented letters sort with their plain letter: "Élan" goes under E.
const _accents = {
  'a': 'àáâãäåāăą',
  'c': 'çćĉċč',
  'd': 'ďđ',
  'e': 'èéêëēĕėęě',
  'g': 'ĝğġģ',
  'h': 'ĥħ',
  'i': 'ìíîïĩīĭįı',
  'j': 'ĵ',
  'k': 'ķ',
  'l': 'ĺļľŀł',
  'n': 'ñńņňŉ',
  'o': 'òóôõöøōŏő',
  'r': 'ŕŗř',
  's': 'śŝşš',
  't': 'ţťŧ',
  'u': 'ùúûüũūŭůűų',
  'w': 'ŵ',
  'y': 'ýÿŷ',
  'z': 'źżž',
};

final _plain = {
  for (final e in _accents.entries)
    for (final rune in e.value.runes) String.fromCharCode(rune): e.key,
};

final _accented = RegExp('[${_plain.keys.join()}]');
final _marks = RegExp('[\u0300-\u036f]'); // accents stored as their own sign
final _leading = RegExp(r'^[^\p{L}\p{N}]+', unicode: true);

/// Small letters, no accents: for searching and sorting.
String foldText(String text) => text
    .toLowerCase()
    .replaceAll(_marks, '')
    .replaceAllMapped(_accented, (m) => _plain[m[0]!]!);

/// What a title sorts by: small letters, no accents, and no brackets,
/// quotes or spaces in front, so `"Hello"` and `(Hello)` both go under H.
String sortKey(String title) {
  final low = foldText(title);
  final key = low.replaceFirst(_leading, '');
  return key.isEmpty ? low : key; // a title of only symbols
}

/// The place in [indexLetters] for a [sortKey].
int letterOf(String key) {
  final first = key.isEmpty ? 0 : key.codeUnitAt(0);
  return first >= 0x61 &&
          first <=
              0x7a // a–z
      ? first - 0x61
      : indexLetters.length - 1;
}

/// A sorted copy of [items]: A to Z, then '#'. Items that sort the same
/// keep the order they came in.
List<T> sortedByTitle<T>(List<T> items, String Function(T item) title) {
  // Each key is worked out once, not at every comparison.
  final rows = [
    for (final (i, item) in items.indexed)
      (item: item, key: sortKey(title(item)), at: i),
  ];
  rows.sort((a, b) {
    final letter = letterOf(a.key).compareTo(letterOf(b.key));
    if (letter != 0) return letter;
    final key = a.key.compareTo(b.key);
    return key != 0 ? key : a.at.compareTo(b.at);
  });
  return [for (final r in rows) r.item];
}

/// The letter of the song at [index], from [letterStarts].
int letterAt(List<int> starts, int index) {
  // The last letter that starts at or before it (letters without songs
  // share the next one's start, so the last is the real one).
  for (var i = starts.length - 1; i > 0; i--) {
    if (starts[i] <= math.max(index, 0)) return i;
  }
  return 0;
}

/// Do these titles run from A to Z (and over a few letters at least), so a
/// letter tells where you are?
bool runsAToZ(Iterable<String> titles) {
  var last = -1;
  var letters = 0;
  for (final title in titles) {
    final letter = letterOf(sortKey(title));
    if (letter < last) return false;
    if (letter > last) letters++;
    last = letter;
  }
  return letters >= 3;
}

/// For each of [indexLetters]: where it starts in a sorted list of titles.
/// A letter without songs points to the next one that has some (or to the
/// end of the list).
List<int> letterStarts(Iterable<String> sortedTitles) {
  final starts = List.filled(indexLetters.length, -1);
  var count = 0;
  for (final title in sortedTitles) {
    final letter = letterOf(sortKey(title));
    if (starts[letter] < 0) starts[letter] = count;
    count++;
  }
  var next = count; // nothing after it: the end
  for (var i = starts.length - 1; i >= 0; i--) {
    if (starts[i] < 0) {
      starts[i] = next;
    } else {
      next = starts[i];
    }
  }
  return starts;
}
