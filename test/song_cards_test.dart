import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/features/library/data/song.dart';
import 'package:ripple/features/library/data/song_cards.dart';

Song song(int id, int n, {String? path, String? title}) => Song(
  id: id,
  title: title ?? 'Title $n',
  artist: 'Artist ${n % 5}',
  album: 'Album',
  albumId: 1,
  duration: Duration(seconds: 120 + n),
  uri: 'content://$id',
  path: path ?? '/music/song$n.mp3',
  dateAdded: DateTime(2026),
);

void main() {
  // Ripple saw ten songs, numbered 1 to 10.
  final before = [for (var n = 1; n <= 10; n++) song(n, n)];
  final wanted = {for (final s in before) s.id};
  final cards = matchSongs(
    wanted: wanted,
    cards: const {},
    library: before,
  ).cards;

  SongMatch now(List<Song> library) =>
      matchSongs(wanted: wanted, cards: cards, library: library);

  test('nothing changed: nothing moves, and the cards stay the same', () {
    final match = now(before);
    expect(match.moves, isEmpty);
    expect(match.rebuilt, isFalse);
    expect(writeCards(match.cards), writeCards(cards));
    expect(writeCards(readCards(writeCards(cards))), writeCards(cards));
  });

  test('all numbers given out anew: every song is found again', () {
    // Song 1 has number 10 now, song 2 number 9…
    final match = now([for (var n = 1; n <= 10; n++) song(11 - n, n)]);
    expect(match.rebuilt, isTrue);
    for (var n = 1; n <= 10; n++) {
      expect(match.moves[n] ?? n, 11 - n);
    }
  });

  test('a new phone: other folders and other numbers', () {
    final match = now([
      for (var n = 1; n <= 10; n++) song(500 + n, n, path: '/sd/song$n.mp3'),
    ]);
    for (var n = 1; n <= 10; n++) {
      expect(match.moves[n], 500 + n);
    }
  });

  test('a song that is gone never turns into another one', () {
    // Renumbered, and song 3 isn't there; its number is song 4's now.
    final library = [
      for (var n = 1; n <= 10; n++)
        if (n != 3) song(n < 3 ? n + 20 : n - 1, n),
    ];
    final match = now(library);
    expect(match.rebuilt, isTrue);
    final aside = match.moves[3]!;
    expect(aside, isNegative);

    // It comes back: found again, from where it was put aside.
    final later = matchSongs(
      wanted: {for (final id in wanted) match.moves[id] ?? id},
      cards: match.cards,
      library: [...library, song(77, 3)],
    );
    expect(later.moves, {aside: 77});
  });

  test('deleted, or the memory card is out: it is kept', () {
    final match = now(before.sublist(4));
    expect(match.moves, isEmpty);
    expect(match.cards.length, 10);
  });

  test('edited tags or a moved file: still the same song', () {
    final match = now([
      song(1, 1, title: 'A better title'),
      song(2, 2, path: '/other/folder/new name.mp3'),
      ...before.sublist(2),
    ]);
    expect(match.moves, isEmpty);
    expect(match.cards[1]!.title, 'A better title');
    expect(match.cards[2]!.path, '/other/folder/new name.mp3');
  });

  test('only two saved songs, and one kept its number by chance', () {
    final few = {1, 2};
    final match = matchSongs(
      wanted: few,
      cards: {1: cards[1]!, 2: cards[2]!},
      library: [song(1, 1), song(2, 7), song(3, 2)],
    );
    expect(match.moves, {2: 3});
  });

  test('damaged cards do no harm', () {
    expect(readCards(null), isEmpty);
    expect(readCards('not json'), isEmpty);
    expect(readCards('{"1": ["only a title"], "x": 3}'), isEmpty);
  });
}
