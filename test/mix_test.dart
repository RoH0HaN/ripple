import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/core/utils/alphabet.dart';
import 'package:ripple/features/library/data/song.dart';
import 'package:ripple/features/mix/mix_logic.dart';

Song song(int id, {String title = 'Song', String? artist, int minutes = 4}) =>
    Song(
      id: id,
      title: title,
      artist: artist ?? 'Artist ${id % 20}',
      album: 'Album',
      albumId: 1,
      duration: Duration(minutes: minutes),
      uri: 'content://$id',
      path: '/music/$id.mp3',
      dateAdded: DateTime(2026),
    );

void main() {
  final now = DateTime(2026, 12, 24, 20);
  SongHabit liked(int daysAgo, [int times = 2]) {
    var h = const SongHabit();
    for (var i = 0; i < times; i++) {
      h = h.played(now.subtract(Duration(days: daysAgo)));
    }
    return h;
  }

  test('the parts of the day', () {
    expect(slotOf(DateTime(2026, 12, 24, 8)), '2026-12-24-morning');
    expect(slotOf(DateTime(2026, 12, 24, 23)), '2026-12-24-night');
    // After midnight it's still last night, also across a year.
    expect(slotOf(DateTime(2027, 1, 1, 2)), '2026-12-31-night');
    expect(
      nextSlotAfter(DateTime(2026, 12, 24, 20)),
      DateTime(2026, 12, 24, 22),
    );
    expect(nextSlotAfter(DateTime(2026, 12, 31, 23)), DateTime(2027, 1, 1, 5));
    expect(nextSlotAfter(DateTime(2027, 1, 1, 2)), DateTime(2027, 1, 1, 5));
  });

  test('habits are saved and read back; old plays fade', () {
    final h = liked(0).skipped();
    final back = SongHabit.fromJson(h.toJson())!;
    expect(back.plays, closeTo(2, 0.001));
    expect(back.skips, 1);
    expect(back.parts, h.parts);
    expect(back.playsAt(now.add(const Duration(days: 30))), closeTo(1, 0.01));
    expect(SongHabit.fromJson('nonsense'), isNull);
  });

  test('a mix: yours first, some new, no repeats, nothing you skip', () {
    final songs = [for (var i = 0; i < 300; i++) song(i)];
    final mix = buildMix(
      songs: [
        ...songs,
        song(999, artist: 'Artist 1', minutes: 70),
      ],
      habits: {
        for (var i = 0; i < 40; i++) i: liked(i),
        for (var i = 100; i < 120; i++)
          i: const SongHabit().skipped().skipped(),
      },
      favourites: {5, 200},
      now: now,
      seed: 7,
    );
    final ids = mix.map((s) => s.id).toSet();
    expect(mix.length, kMixSize);
    expect(ids.length, kMixSize);
    expect(ids.where((i) => i < 40 || i == 200).length, greaterThan(14));
    expect(ids.any((i) => i >= 40 && i != 200), isTrue); // some new ones
    expect(ids.any((i) => i >= 100 && i < 120), isFalse);
    expect(ids, isNot(contains(999))); // over an hour long
  });

  test('works with an empty and a tiny library', () {
    List<Song> make(List<Song> songs) => buildMix(
      songs: songs,
      habits: const {},
      favourites: const {},
      now: now,
      seed: 1,
    );
    expect(make(const []), isEmpty);
    expect(make([song(1), song(2)]).length, 2);
  });

  test('the name suits the songs, and a new mix gets a new one', () {
    final rainy = [for (var i = 0; i < 6; i++) song(i, title: 'Barish $i')];
    final names = {for (var s = 0; s < 40; s++) nameMix(rainy, now, s)};
    expect(names, contains('Umbrella for Two'));
    expect(names, isNot(contains('Kitchen Disco')));
    for (var s = 0; s < 40; s++) {
      expect(
        nameMix(rainy, now, s, not: 'Umbrella for Two'),
        isNot('Umbrella for Two'),
      );
    }
  });

  test('searching ignores accents and capitals', () {
    expect(foldText('Élan VITAL'), 'elan vital');
  });
}
