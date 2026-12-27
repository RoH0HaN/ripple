/// How "your mix" is made: plain Dart, no Flutter, so it's easy to test.
/// Everything here works on what this phone has learned; nothing is sent.
library;

import 'dart:math';

import '../library/data/collections.dart' show artistSplit;
import '../library/data/song.dart';

/// The four mixes of a day.
enum DayPart {
  morning('morning', 5),
  afternoon('afternoon', 11),
  evening('evening', 17),
  night('night', 22);

  const DayPart(this.label, this.from);
  final String label;
  final int from; // the hour it starts

  static DayPart at(DateTime t) => switch (t.hour) {
    >= 5 && < 11 => morning,
    >= 11 && < 17 => afternoon,
    >= 17 && < 22 => evening,
    _ => night,
  };
}

/// Names one mix's time, like "2026-12-24-night". After midnight it's still
/// the night of the day before.
String slotOf(DateTime t) {
  final day = t.hour < DayPart.morning.from
      ? DateTime(t.year, t.month, t.day - 1)
      : t;
  return '${day.year}-${day.month}-${day.day}-${DayPart.at(t).name}';
}

/// The day a mix is for, like "2026-12-24". It starts at five, not midnight.
String dayOf(DateTime t) {
  final slot = slotOf(t);
  return slot.substring(0, slot.lastIndexOf('-'));
}

/// When the next mix is due.
DateTime nextSlotAfter(DateTime t) {
  for (final part in DayPart.values) {
    if (t.hour < part.from) return DateTime(t.year, t.month, t.day, part.from);
  }
  return DateTime(t.year, t.month, t.day + 1, DayPart.morning.from);
}

/// What Ripple remembers about one song.
class SongHabit {
  const SongHabit({
    this.plays = 0,
    this.skips = 0,
    this.lastPlayed = 0,
    this.parts = const [0, 0, 0, 0],
  });

  /// Real plays (half the song or more), worth half as much every 30 days,
  /// so the mix follows your taste of now. As it was at [lastPlayed].
  final double plays;

  /// Skipped within the first seconds; each real play halves it.
  final double skips;
  final int lastPlayed; // milliseconds since 1970
  final List<int> parts; // plays per [DayPart]

  static const _halfLife = 30 * 24 * 3600 * 1000;

  double playsAt(DateTime now) {
    final age = max(0, now.millisecondsSinceEpoch - lastPlayed);
    return plays * pow(0.5, age / _halfLife);
  }

  SongHabit played(DateTime now) => SongHabit(
    plays: playsAt(now) + 1,
    skips: skips / 2,
    lastPlayed: now.millisecondsSinceEpoch,
    parts: [
      for (final p in DayPart.values)
        parts[p.index] + (p == DayPart.at(now) ? 1 : 0),
    ],
  );

  SongHabit skipped() => SongHabit(
    plays: plays,
    skips: skips + 1,
    lastPlayed: lastPlayed,
    parts: parts,
  );

  List<num> toJson() => [
    (plays * 1000).round() / 1000,
    (skips * 1000).round() / 1000,
    lastPlayed,
    ...parts,
  ];

  static SongHabit? fromJson(Object? json) {
    if (json is! List || json.length != 7 || json.any((v) => v is! num)) {
      return null;
    }
    final n = json.cast<num>();
    return SongHabit(
      plays: n[0].toDouble(),
      skips: n[1].toDouble(),
      lastPlayed: n[2].toInt(),
      parts: [for (var i = 3; i < 7; i++) n[i].toInt()],
    );
  }
}

/// Songs Ripple must know you like before it makes a mix.
const kMixNeeds = 8;

/// Songs in a mix.
const kMixSize = 25;

/// Long files (podcasts, DJ sets) don't belong in a mix.
const _tooLong = Duration(minutes: 20);

/// The first artist, for "same artist" ('' = unknown).
String mainArtist(Song s) {
  final a = s.artist.split(artistSplit).first.trim();
  return a.toLowerCase() == 'unknown artist' ? '' : a;
}

final _channel = RegExp(
  r'vevo|official|music|records|recordz|films?\b|movies|entertainment|'
  r'studios?\b|channel|company|lyric|\btv\b|t-?series|saregama|shemaroo|'
  r'\beros\b|\byrf\b|\bsvf\b|\btips\b|\bvenus\b|\bultra\b',
  caseSensitive: false,
);

/// Files from YouTube often have the channel or the record company as their
/// artist ("SonyMusicIndiaVEVO", "T-Series"). Not someone to have a crush on.
bool looksLikeChannel(String artist) => _channel.hasMatch(artist);

/// Songs you've really played, or hearted.
Set<int> likedSongs(Map<int, SongHabit> habits, Iterable<int> favourites) => {
  for (final e in habits.entries)
    if (e.value.plays > 0) e.key,
  ...favourites,
};

/// The mixes you can ask for.
enum MixKind {
  now('For now'),
  loved('Most loved'),
  missed('Missed'),
  fresh('New to you');

  const MixKind(this.label);
  final String label;

  /// What a mix made at [t] is for, and it stays until that's over: the usual
  /// one a part of the day, the others the whole day.
  String slotAt(DateTime t) => this == now ? slotOf(t) : dayOf(t);
}

/// Why a song is in the mix.
enum MixWhy { loved, missed, fresh }

/// Songs in "Missed" and "New to you" needed for one that's worth playing.
const kMixFew = 5;

/// How many earlier mixes a new one tries not to repeat.
const kMixRemember = 4;

/// Picks the songs, in playing order: mostly what you play (more so what
/// you play at this time of day), some you loved but haven't heard for
/// weeks, and a few you never played by artists you like. The other [kind]s
/// are made of one of these alone.
///
/// [recent]: the songs of earlier mixes, the newest first. They come back
/// less easily, so tomorrow's mix isn't today's again.
///
/// [elsewhere]: the songs of the other mixes you have now. They come less
/// easily too, so the mixes aren't all alike.
///
/// Empty when there's nothing (or, for "Missed" and "New to you", too
/// little) to make it from.
List<(Song, MixWhy)> pickMix({
  required List<Song> songs,
  required Map<int, SongHabit> habits,
  required Set<int> favourites,
  required DateTime now,
  required int seed,
  MixKind kind = MixKind.now,
  List<Set<int>> recent = const [],
  Set<int> elsewhere = const {},
}) {
  final random = Random(seed);
  final part = DayPart.at(now);
  final liked = likedSongs(habits, favourites);
  final pool = [
    for (final s in songs)
      if (s.duration < _tooLong) s,
  ];

  // How much you like each artist, from all their songs together.
  final artists = <String, double>{};
  for (final s in pool) {
    if (!liked.contains(s.id)) continue;
    final a = mainArtist(s).toLowerCase();
    if (a.isEmpty) continue;
    final love =
        (habits[s.id]?.playsAt(now) ?? 0) + (favourites.contains(s.id) ? 1 : 0);
    artists[a] = (artists[a] ?? 0) + love;
  }

  // In the last mix, or the ones before it: 1, 0.5, 0.33…, added up.
  double seen(int id) {
    var sum = elsewhere.contains(id) ? 0.6 : 0.0;
    for (final (i, mix) in recent.indexed) {
      if (mix.contains(id)) sum += 1 / (i + 1);
    }
    return sum;
  }

  final familiar = <(Song, double)>[];
  final forgotten = <(Song, double)>[];
  final fresh = <(Song, double)>[];
  final rest = <(Song, double)>[];
  for (final s in pool) {
    final h = habits[s.id] ?? const SongHabit();
    final heart = favourites.contains(s.id);
    final luck = random.nextDouble();
    final annoying = log(1 + h.skips);
    final again = seen(s.id);
    if (liked.contains(s.id)) {
      final all = h.parts.fold(0, (a, b) => a + b);
      final fits = all == 0 ? 0.25 : h.parts[part.index] / all;
      final ago = now.millisecondsSinceEpoch - h.lastPlayed;
      final justHeard =
          ago >= 0 && ago < const Duration(hours: 5).inMilliseconds;
      final love = log(1 + h.playsAt(now)) + (heart ? 0.8 : 0);
      final score = kind == MixKind.loved
          // Your very own top songs: the time of day doesn't matter.
          ? love * 1.5 + luck * 0.6 - annoying * 0.5 - again * 0.3
          : love +
                fits * 0.9 +
                luck -
                annoying * 0.7 -
                again * 0.7 -
                (justHeard ? 0.8 : 0);
      familiar.add((s, score));
      if (h.lastPlayed > 0 && ago > const Duration(days: 21).inMilliseconds) {
        forgotten.add((
          s,
          luck + (heart ? 0.5 : 0) + 0.3 * log(1 + h.plays) - again,
        ));
      }
    } else if (h.skips < 2) {
      final love = artists[mainArtist(s).toLowerCase()] ?? 0;
      if (love > 0) {
        fresh.add((s, log(1 + love) + luck * 1.5 - annoying - again * 1.5));
      } else {
        rest.add((s, luck - again));
      }
    }
  }
  for (final list in [familiar, forgotten, fresh, rest]) {
    list.sort((a, b) => b.$2.compareTo(a.$2));
  }

  final picked = <int, (Song, MixWhy)>{};
  final perArtist = <String, int>{};
  void take(List<(Song, double)> from, MixWhy why, int upTo, {int most = 5}) {
    for (final (s, _) in from) {
      if (picked.length >= upTo) return;
      if (picked.containsKey(s.id)) continue;
      final a = mainArtist(s).toLowerCase();
      final n = perArtist[a] ?? 0;
      if (a.isNotEmpty && n >= most) continue;
      perArtist[a] = n + 1;
      picked[s.id] = (s, why);
    }
  }

  switch (kind) {
    case MixKind.now:
      take(familiar, MixWhy.loved, 15);
      take(forgotten, MixWhy.missed, picked.length + 4);
      take(fresh, MixWhy.fresh, min(kMixSize, picked.length + 6));
      take(familiar, MixWhy.loved, kMixSize);
      take(fresh, MixWhy.fresh, kMixSize);
      // Few artists? Then more of each. A tiny library gets a few surprises.
      take(familiar, MixWhy.loved, kMixSize, most: kMixSize);
      take(rest, MixWhy.fresh, 12, most: kMixSize);
    case MixKind.loved:
      take(familiar, MixWhy.loved, kMixSize, most: 6);
      take(familiar, MixWhy.loved, kMixSize, most: kMixSize);
    case MixKind.missed:
      take(forgotten, MixWhy.missed, kMixSize, most: 6);
      take(forgotten, MixWhy.missed, kMixSize, most: kMixSize);
      if (picked.length < kMixFew) return const [];
    case MixKind.fresh:
      take(fresh, MixWhy.fresh, 18, most: 4);
      // Some by artists you don't know yet, too.
      take(rest, MixWhy.fresh, kMixSize, most: 2);
      take(fresh, MixWhy.fresh, kMixSize, most: kMixSize);
      if (picked.length < kMixFew) return const [];
  }
  return _inOrder(picked.values.toList(), random);
}

/// The playing order. Songs you know carry the others: it opens with a
/// favourite, and the ones that are new to you are spread out in between,
/// so there are never many strangers in a row. The same artist is kept
/// apart from itself where that's possible.
List<(Song, MixWhy)> _inOrder(List<(Song, MixWhy)> picked, Random random) {
  if (picked.isEmpty) return const [];
  final known = [
    for (final p in picked)
      if (p.$2 != MixWhy.fresh) p,
  ];
  final others = [
    for (final p in picked)
      if (p.$2 == MixWhy.fresh) p,
  ];
  final order = [known.isEmpty ? others.removeAt(0) : known.removeAt(0)];
  known.shuffle(random);
  others.shuffle(random);

  final total = known.length + others.length;
  final strangers = others.length;
  var used = 0;
  for (var i = 0; i < total; i++) {
    // The next stranger is due once its even share of the mix has passed.
    // (Never right after the first song.)
    final due = used < strangers * i / total;
    final from = others.isEmpty || (!due && known.isNotEmpty) ? known : others;
    if (identical(from, others)) used++;
    final last = mainArtist(order.last.$1).toLowerCase();
    final at = from.indexWhere((p) => mainArtist(p.$1).toLowerCase() != last);
    order.add(from.removeAt(at < 0 ? 0 : at));
  }
  return order;
}

/// Just the songs of the usual mix (see [pickMix]).
List<Song> buildMix({
  required List<Song> songs,
  required Map<int, SongHabit> habits,
  required Set<int> favourites,
  required DateTime now,
  required int seed,
}) => [
  for (final (song, _) in pickMix(
    songs: songs,
    habits: habits,
    favourites: favourites,
    now: now,
    seed: seed,
  ))
    song,
];

/// "14 you love, 4 you haven't heard in a while and 7 new to you".
String mixRecipe(Map<MixWhy, int> counts) {
  final parts = [
    for (final why in MixWhy.values)
      if ((counts[why] ?? 0) > 0)
        '${counts[why]} ${switch (why) {
          MixWhy.loved => 'you love',
          MixWhy.missed => 'you haven\'t heard in a while',
          MixWhy.fresh => 'new to you',
        }}',
  ];
  if (parts.length < 2) return parts.join();
  return '${parts.sublist(0, parts.length - 1).join(', ')} and ${parts.last}';
}

// ---------------- The name ----------------

/// Words in song titles that give a mix its mood (English, and Hindi and
/// Bengali as they're usually typed), with names to match.
const _moods = <({List<String> words, List<String> names})>[
  (
    words: [
      'rain', 'barish', 'baarish', 'saawan', 'sawan', 'brishti', 'monsoon', //
      'megh', 'badal',
    ],
    names: [
      'Umbrella for Two',
      'Puddle Jumping',
      'Chai & Raindrops',
      'Cloudy with Good Songs',
    ],
  ),
  (
    words: [
      'party', 'dance', 'nach', 'nachde', 'dj', 'disco', 'club', 'bhangra', //
      'jhoom', 'beat',
    ],
    names: [
      'Dancing in Socks',
      'Kitchen Disco',
      'Main Character Energy',
      'Shoes Optional',
    ],
  ),
  (
    words: [
      'broken', 'alone', 'lonely', 'tears', 'cry', 'goodbye', 'judaai', //
      'judai', 'tanha', 'tanhai', 'bewafa', 'alvida', 'sad', 'dard', 'kanna',
    ],
    names: [
      'Blanket & Feelings',
      'It\'s Okay, Hug This',
      'Ice Cream Therapy',
      'Soft Hearts Club',
    ],
  ),
  (
    words: [
      'love', 'ishq', 'pyaar', 'pyar', 'dil', 'mohabbat', 'heart', 'jaan', //
      'sanam', 'kesariya', 'tum', 'tumi', 'bhalobasha', 'humsafar', 'romance',
    ],
    names: [
      'Butterflies & Basslines',
      'Heart Eyes Only',
      'Tiny Love Letters',
      'Blushing Quietly',
      'Two Straws, One Shake',
    ],
  ),
  (
    words: [
      'night', 'raat', 'raatan', 'moon', 'chand', 'chaand', 'star', 'stars', //
      'midnight', 'taare', 'raate',
    ],
    names: [
      'Moonlight Munchies',
      'Counting Stars, Losing Count',
      'The Moon Said Hi',
      'Fireflies in a Jar',
    ],
  ),
  (
    words: ['dream', 'dreams', 'khwab', 'khaab', 'sapna', 'sapne', 'swapno'],
    names: [
      'Pillow Clouds',
      'Daydream Delivery',
      'Head in the Clouds',
      'Sleepy Little Wishes',
    ],
  ),
  (
    words: [
      'safar', 'road', 'musafir', 'drive', 'ride', 'journey', 'raasta', //
      'highway', 'zindagi', 'manzil',
    ],
    names: [
      'Window Seat, Please',
      'Snacks & Sing-Alongs',
      'Long Way Home',
      'Lost, But Happily',
    ],
  ),
  (
    words: [
      'lofi', 'lo-fi', 'slowed', 'reverb', 'acoustic', 'unplugged', 'piano', //
      'chill', 'calm',
    ],
    names: [
      'Warm Socks, Soft Songs',
      'Slow Like Honey',
      'Cozy Little Corner',
      'Marshmallow Mode',
    ],
  ),
  (
    words: [
      'yaar',
      'yaara',
      'yaari',
      'dosti',
      'dost',
      'friend',
      'friends',
      'bondhu',
    ],
    names: [
      'Partners in Crime',
      'Shared Fries',
      'Inside Jokes',
      'Same Braincell',
    ],
  ),
];

const _byKind = {
  MixKind.loved: [
    'Worn-Out Favourites',
    'Songs With Your Name On',
    'Still Not Tired of These',
    'The Good Stuff',
    'Hearts All Over',
  ],
  MixKind.missed: [
    'Found Under the Sofa',
    'Hello Again, You',
    'Long Time No Hear',
    'Old Friends, Same Jokes',
    'Dusty Little Gems',
  ],
  MixKind.fresh: [
    'First Date Songs',
    'Nice to Meet You',
    'Tiny Adventures',
    'Never Have I Ever Heard',
    'Fresh Out of the Oven',
  ],
};

const _byPart = {
  DayPart.morning: [
    'Sunshine & Toast',
    'Five More Minutes',
    'Sleepy Eyes, Happy Ears',
    'First Sip of Chai',
    'Good Morning, You',
  ],
  DayPart.afternoon: [
    'Half Past Happy',
    'Sunbeam Nap',
    'Lemonade Hours',
    'Mango O\'Clock',
    'Just One More Song',
  ],
  DayPart.evening: [
    'Golden Hour Giggles',
    'Fairy Lights On',
    'Samosa & Sunsets',
    'Kick Off Your Shoes',
    'Sky Turning Pink',
  ],
  DayPart.night: [
    'Past Your Bedtime',
    'Whispers & Blankets',
    'Midnight Cookies',
    'Quiet Little Hours',
    'The World Is Asleep',
  ],
};

/// A cute name that suits the songs: their mood if the titles show one, a
/// favourite artist if there's a lot of them, else the time of day.
String nameMix(
  List<Song> songs,
  DateTime now,
  int seed, {
  String? not, // the name it had: a new mix gets a new one
  MixKind kind = MixKind.now,
}) {
  final random = Random(seed);
  // The special ones have names of their own.
  final own = _byKind[kind];
  if (own != null) {
    final left = [
      for (final n in own)
        if (n != not) n,
    ];
    return left[random.nextInt(left.length)];
  }
  final options = <String>[];

  final titles = [
    for (final s in songs)
      s.title.toLowerCase().split(RegExp(r'[^\p{L}\p{N}-]+', unicode: true)),
  ];
  var best = 2; // a mood needs at least 3 songs
  for (final mood in _moods) {
    final n = titles.where((t) => t.any(mood.words.contains)).length;
    if (n > best) {
      best = n;
      options
        ..clear()
        ..addAll(mood.names);
    }
  }

  final count = <String, int>{};
  for (final s in songs) {
    final a = mainArtist(s);
    if (a.isEmpty || looksLikeChannel(a)) continue;
    count[a] = (count[a] ?? 0) + 1;
  }
  if (options.isEmpty && count.isNotEmpty) {
    final top = count.entries.reduce((a, b) => b.value > a.value ? b : a);
    if (top.value >= 5 && top.key.length <= 18) {
      final a = top.key;
      options.addAll(['A Little Crush on $a', '$a & Cuddles', 'Dear $a,']);
    }
  }
  if (options.length < 3) options.addAll(_byPart[DayPart.at(now)]!);

  options.remove(not);
  return options[random.nextInt(options.length)];
}
