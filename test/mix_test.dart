import 'package:flutter_test/flutter_test.dart';
import 'package:ripple/core/utils/alphabet.dart';
import 'package:ripple/features/library/data/song.dart';
import 'package:ripple/features/mix/mix_logic.dart';
import 'package:ripple/features/mix/mix_stack.dart' show stackDepth;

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

  test('the usual mix lasts a part of the day, the others a day', () {
    final evening = DateTime(2026, 12, 24, 20);
    final lateNight = DateTime(2026, 12, 25, 2);
    final morning = DateTime(2026, 12, 25, 8);
    expect(MixKind.now.slotAt(evening), '2026-12-24-evening');
    for (final kind in [MixKind.loved, MixKind.missed, MixKind.fresh]) {
      expect(kind.slotAt(evening), '2026-12-24');
      expect(kind.slotAt(lateNight), '2026-12-24');
      expect(kind.slotAt(morning), '2026-12-25');
    }
  });

  test('the stack: every card has its place, whichever way you swipe', () {
    // Standing still: 0 in front, the others behind it in turn.
    expect([for (var i = 0; i < 4; i++) stackDepth(i, 0, 4)], [0, 1, 2, 3]);
    expect([for (var i = 0; i < 4; i++) stackDepth(i, 1, 4)], [3, 0, 1, 2]);
    // Halfway to the next: the first is leaving, the second comes up.
    expect(stackDepth(0, 0.5, 4), -0.5);
    expect(stackDepth(1, 0.5, 4), 0.5);
    // Halfway back from the first: the last one comes in from the left.
    expect(stackDepth(3, -0.5, 4), -0.5);
    expect(stackDepth(0, -0.5, 4), 0.5);
    // Two cards, and far along.
    expect(stackDepth(0, 0.25, 2), -0.25);
    expect(stackDepth(1, 41, 2), 0);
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

  group('the kinds of mix', () {
    final songs = [for (var i = 0; i < 300; i++) song(i)];
    final habits = {for (var i = 0; i < 60; i++) i: liked(i)};
    List<(Song, MixWhy)> pick(
      MixKind kind, {
      List<Set<int>> recent = const [],
      int seed = 3,
    }) => pickMix(
      songs: songs,
      habits: habits,
      favourites: const {},
      now: now,
      seed: seed,
      kind: kind,
      recent: recent,
    );

    test('each is made of its own songs', () {
      expect(pick(MixKind.loved).every((p) => p.$1.id < 60), isTrue);
      expect(
        pick(MixKind.missed).every((p) => p.$1.id > 20 && p.$1.id < 60),
        isTrue,
      );
      expect(pick(MixKind.fresh).every((p) => p.$1.id >= 60), isTrue);
      for (final kind in MixKind.values) {
        final ids = {for (final (s, _) in pick(kind)) s.id};
        expect(ids.length, kMixSize);
      }
    });

    test('nothing missed yet: no such mix', () {
      final none = pickMix(
        songs: songs,
        habits: {for (var i = 0; i < 30; i++) i: liked(1)},
        favourites: const {},
        now: now,
        seed: 1,
        kind: MixKind.missed,
      );
      expect(none, isEmpty);
    });

    test('never three new songs in a row, and it opens with a favourite', () {
      for (var seed = 0; seed < 50; seed++) {
        final mix = pick(MixKind.now, seed: seed);
        expect(mix.first.$2, isNot(MixWhy.fresh));
        for (var i = 2; i < mix.length; i++) {
          final row = mix.sublist(i - 2, i + 1);
          expect(row.every((p) => p.$2 == MixWhy.fresh), isFalse);
        }
      }
    });

    test('a new mix brings other songs than the last one', () {
      var same = 0, sameWithout = 0;
      for (var seed = 0; seed < 30; seed++) {
        final first = {
          for (final (s, _) in pick(MixKind.now, seed: seed)) s.id,
        };
        Set<int> next(List<Set<int>> recent) => {
          for (final (s, _) in pick(
            MixKind.now,
            seed: seed + 500,
            recent: recent,
          ))
            s.id,
        };
        same += next([first]).intersection(first).length;
        sameWithout += next(const []).intersection(first).length;
      }
      expect(same, lessThan(sameWithout));
    });

    test('the usual mix picks around the songs in the others', () {
      var same = 0, sameWithout = 0;
      for (var seed = 0; seed < 30; seed++) {
        final loved = {
          for (final (s, _) in pick(MixKind.loved, seed: seed)) s.id,
        };
        Set<int> usual(Set<int> elsewhere) => {
          for (final (s, _) in pickMix(
            songs: songs,
            habits: habits,
            favourites: const {},
            now: now,
            seed: seed + 100,
            elsewhere: elsewhere,
          ))
            s.id,
        };
        same += usual(loved).intersection(loved).length;
        sameWithout += usual(const {}).intersection(loved).length;
      }
      expect(same, lessThan(sameWithout));
    });

    test('what it is made of, in words', () {
      expect(mixRecipe({MixWhy.loved: 25}), '25 you love');
      expect(
        mixRecipe({MixWhy.loved: 14, MixWhy.missed: 4, MixWhy.fresh: 7}),
        '14 you love, 4 you haven\'t heard in a while and 7 new to you',
      );
    });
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

  test('a mix is named after a singer, never after a channel', () {
    for (final name in [
      'SonyMusicIndiaVEVO',
      'T-Series',
      'Tips Official',
      'Zee Music Company',
      'Speed Records',
      'SVF',
    ]) {
      expect(looksLikeChannel(name), isTrue, reason: name);
    }
    for (final name in [
      'Shreya Ghoshal',
      'Arijit Singh',
      'Jal',
      'A.R. Rahman',
      'Pritam Chakraborty',
      'Atif Aslam',
      'Ninja',
      'Agnee',
    ]) {
      expect(looksLikeChannel(name), isFalse, reason: name);
    }
    List<Song> by(String artist) => [
      for (var i = 0; i < 9; i++) song(i, title: 'Xyz $i', artist: artist),
    ];
    final vevo = {
      for (var s = 0; s < 40; s++) nameMix(by('SonyMusicIndiaVEVO'), now, s),
    };
    expect(vevo.any((n) => n.contains('Sony')), isFalse);
    final shreya = {
      for (var s = 0; s < 40; s++) nameMix(by('Shreya Ghoshal'), now, s),
    };
    expect(shreya, contains('A Little Crush on Shreya Ghoshal'));
  });

  test('searching ignores accents and capitals', () {
    expect(foldText('Élan VITAL'), 'elan vital');
  });
}
