import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../../core/utils/alphabet.dart';
import 'song.dart';

/// What a song is, apart from its number. Playlists, favourites and your
/// habits remember songs by the number Android gives a file, and that can
/// change: on a new phone, after Android rebuilds its list, sometimes when a
/// file is moved. With this card Ripple finds the song again.
@immutable
class SongCard {
  const SongCard({
    required this.title,
    required this.artist,
    required this.ms,
    required this.path,
  });
  SongCard.of(Song s)
    : this(
        title: s.title,
        artist: s.artist,
        ms: s.duration.inMilliseconds,
        path: s.path,
      );

  final String title;
  final String artist;
  final int ms;
  final String path;

  String get fileName => path.split('/').last;
  String get key => '${foldText(title).trim()}|${foldText(artist).trim()}';

  bool _asLong(SongCard o, int within) => (ms - o.ms).abs() <= within;

  /// Surely, or very likely, the same song: tags can be edited and files
  /// renamed, but not everything at once.
  bool sameAs(SongCard o) =>
      path == o.path ||
      (_asLong(o, 2000) &&
          (fileName == o.fileName ||
              foldText(title).trim() == foldText(o.title).trim()));

  List<Object> toJson() => [title, artist, ms, path];

  static SongCard? fromJson(Object? j) => switch (j) {
    [
      final String title,
      final String artist,
      final int ms,
      final String path,
    ] =>
      SongCard(title: title, artist: artist, ms: ms, path: path),
    _ => null,
  };
}

Map<int, SongCard> readCards(String? raw) {
  final cards = <int, SongCard>{};
  if (raw == null || raw.isEmpty) return cards;
  try {
    for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries) {
      final id = int.tryParse(e.key);
      final card = SongCard.fromJson(e.value);
      if (id != null && card != null) cards[id] = card;
    }
  } catch (e) {
    debugPrint('Library: reading the song cards failed: $e');
  }
  return cards;
}

String writeCards(Map<int, SongCard> cards) => jsonEncode({
  for (final id in cards.keys.toList()..sort()) '$id': cards[id]!.toJson(),
});

/// What [matchSongs] found.
@immutable
class SongMatch {
  const SongMatch(this.moves, this.cards, {required this.rebuilt});

  /// Old number → new number. A new number below zero = put aside: the song
  /// isn't here now, and its old number belongs to another song.
  final Map<int, int> moves;
  final Map<int, SongCard> cards;

  /// Android gave every song another number (or this is another phone).
  final bool rebuilt;
}

/// Compares the songs Ripple remembers ([wanted], with the [cards] it has of
/// them) with the ones on the phone now ([library]).
SongMatch matchSongs({
  required Set<int> wanted,
  required Map<int, SongCard> cards,
  required List<Song> library,
}) {
  final byId = {for (final s in library) s.id: s};

  // Only made when a song has to be found again, so hardly ever.
  Map<String, List<Song>> sorted(String Function(SongCard card) by) {
    final groups = <String, List<Song>>{};
    for (final s in library) {
      (groups[by(SongCard.of(s))] ??= []).add(s);
    }
    return groups;
  }

  late final byPath = {for (final s in library) s.path: s};
  late final byKey = sorted((card) => card.key);
  late final byFile = sorted((card) => card.fileName);

  Song? find(SongCard card) {
    bool asLong(Song s, int within) =>
        (s.duration.inMilliseconds - card.ms).abs() <= within;
    final there = byPath[card.path];
    if (there != null && asLong(there, 3000)) return there;
    // Moved: the same song in another place. The same file name wins, if
    // there are several copies.
    final alike = [
      for (final s in byKey[card.key] ?? const <Song>[])
        if (asLong(s, 2000)) s,
    ];
    for (final s in alike) {
      if (SongCard.of(s).fileName == card.fileName) return s;
    }
    if (alike.isNotEmpty) return alike.first;
    // Its tags were edited too.
    final named = [
      for (final s in byFile[card.fileName] ?? const <Song>[])
        if (asLong(s, 1000)) s,
    ];
    return named.length == 1 ? named.single : null;
  }

  // Were the numbers given out anew? One song that looks different may just
  // have been edited. But not if it's longer or shorter now (editing doesn't do
  // that), if the one Ripple knew turns up under another number, or if
  // several (or all) of them are different.
  var here = 0, different = 0, another = 0, sameFile = 0;
  for (final id in wanted) {
    final card = cards[id], song = byId[id];
    if (card == null) continue;
    if (song != null) {
      here++;
      final there = SongCard.of(song);
      if (card.sameAs(there)) continue;
      different++;
      if (!card._asLong(there, 2000) || find(card) != null) another++;
    } else if (byPath[card.path] != null) {
      sameFile++; // the very same file, with another number
    }
  }
  final rebuilt =
      another > 0 ||
      different >= 3 ||
      (different > 0 && different == here) ||
      sameFile >= 3;

  final moves = <int, int>{};
  final now = <int, SongCard>{};
  var aside = 0; // the lowest number used for a song put aside
  for (final id in wanted.followedBy(cards.keys)) {
    if (id < aside) aside = id;
  }
  for (final id in wanted) {
    final card = cards[id], song = byId[id];
    if (card == null) {
      // The first time Ripple sees to this one: note what it is.
      if (song != null) now[id] = SongCard.of(song);
      continue;
    }
    if (song != null && (!rebuilt || card.sameAs(SongCard.of(song)))) {
      now[id] = SongCard.of(song);
      continue;
    }
    final found = find(card);
    if (found != null) {
      moves[id] = found.id;
      now[found.id] = SongCard.of(found);
    } else if (rebuilt && id >= 0) {
      // Not here (yet), and its number is, or will be, another song's.
      moves[id] = --aside;
      now[aside] = card;
    } else {
      now[id] = card; // deleted, hidden, or its memory card is out: keep it
    }
  }
  return SongMatch(moves, now, rebuilt: rebuilt);
}
