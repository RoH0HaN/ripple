import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../library/data/song.dart';
import '../library/library_providers.dart';
import 'habits.dart';
import 'mix_logic.dart';

/// One of your mixes.
@immutable
class Mix {
  const Mix({
    required this.slot,
    required this.round,
    required this.name,
    required this.songs,
    required this.part,
    this.playlistId,
    this.kind = MixKind.now,
    this.counts = const {},
  });
  final MixKind kind;
  final Map<MixWhy, int> counts; // what it's made of
  final String slot; // the time it's for, see MixKind.slotAt
  final int round; // how often "New mix" was tapped
  final String name;
  final List<Song> songs;
  final DayPart part;
  final int? playlistId; // the playlist it was saved as
}

/// How many songs Ripple knows you like (for "getting to know you").
final mixKnowsProvider = Provider<int>((ref) {
  final habits = ref.watch(habitsProvider);
  final favourites = ref.watch(favouriteIdsProvider).value ?? const [];
  final byId = ref.watch(songsByIdProvider);
  return likedSongs(habits.songs, favourites).where(byId.containsKey).length;
});

/// Your mixes, or none while Ripple is still getting to know you. A kind
/// there's too little for ("Missed" needs a while) is left out. They stay the
/// same until their time is over (also after a restart), so they don't change
/// under your fingers.
final mixesProvider = AsyncNotifierProvider<MixesNotifier, Map<MixKind, Mix>>(
  MixesNotifier.new,
);

/// The mix in front of the stack. It starts with the one for now.
final mixFrontProvider = NotifierProvider<MixFrontNotifier, MixKind>(
  MixFrontNotifier.new,
);

class MixFrontNotifier extends Notifier<MixKind> {
  @override
  MixKind build() => MixKind.now;
  void show(MixKind kind) => state = kind;
}

class MixesNotifier extends AsyncNotifier<Map<MixKind, Mix>> {
  static const _key = 'mix.all';
  static const _oldKey = 'mix.now'; // up to Ripple 1.0.17: only one mix
  static const _recentKey = 'mix.recents';

  /// For each kind, the songs of the last mixes, the newest first: a new one
  /// tries to bring others.
  Map<MixKind, List<Set<int>>>? _recent;

  Future<void> _readRecent() async {
    if (_recent != null) return;
    final all = <MixKind, List<Set<int>>>{};
    try {
      final raw = await ref.read(databaseProvider).readValue(_recentKey);
      if (raw != null && raw.isNotEmpty) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        for (final kind in MixKind.values) {
          if (j[kind.name] case final List<dynamic> list) {
            all[kind] = [
              for (final mix in list.whereType<List>())
                mix.whereType<int>().toSet(),
            ];
          }
        }
      }
    } catch (e) {
      debugPrint('Mix: reading the earlier mixes failed: $e');
    }
    _recent ??= all;
  }

  /// Saves the mixes, and notes the songs of the [made] ones.
  Future<void> _write(
    Map<MixKind, Mix> mixes, {
    List<Mix> made = const [],
  }) async {
    final db = ref.read(databaseProvider);
    final recent = _recent ??= {};
    for (final mix in made) {
      recent[mix.kind] = [
        {for (final s in mix.songs) s.id},
        ...?recent[mix.kind],
      ].take(kMixRemember).toList();
    }
    final noted = made.isEmpty
        ? null
        : jsonEncode({
            for (final e in recent.entries)
              e.key.name: [for (final ids in e.value) ids.toList()],
          });
    try {
      await db.writeValue(
        _key,
        jsonEncode([for (final mix in mixes.values) _toJson(mix)]),
      );
      if (noted != null) await db.writeValue(_recentKey, noted);
    } catch (e) {
      debugPrint('Mix: saving the mixes failed: $e');
    }
  }

  @override
  Future<Map<MixKind, Mix>> build() async {
    // Rebuilds when the songs change, and once Ripple knows enough; not at
    // every song you play.
    final loadingSongs = ref.watch(songsProvider.future);
    final enough = ref.watch(mixKnowsProvider.select((n) => n >= kMixNeeds));
    final ready = ref.watch(habitsProvider.select((h) => h.loaded));

    // The next part of the day brings new ones.
    final now = DateTime.now();
    final timer = Timer(
      nextSlotAfter(now).difference(now) + const Duration(seconds: 1),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);

    final songs = await loadingSongs;
    if (!ready || !ref.mounted) return const {};

    final before = await _read(songs);
    if (!ref.mounted) return const {};
    final mixes = {
      for (final mix in before.values)
        if (mix.slot == mix.kind.slotAt(now)) mix.kind: mix,
    };
    if (!enough || mixes.length == MixKind.values.length) return mixes;

    await _readRecent();
    if (!ref.mounted) return const {};
    final made = <Mix>[];
    // The special ones first: the usual one then picks around them.
    for (final kind in [
      MixKind.loved,
      MixKind.missed,
      MixKind.fresh,
      MixKind.now,
    ]) {
      if (mixes.containsKey(kind)) continue;
      final mix = _make(
        songs,
        now,
        kind: kind,
        round: 0,
        not: before[kind]?.name,
        others: mixes.values,
      );
      if (mix != null) {
        mixes[kind] = mix;
        made.add(mix);
      }
      // A breath in between, so a big library doesn't hold up the screen.
      await Future<void>.delayed(Duration.zero);
      if (!ref.mounted) return const {};
    }
    final all = _inOrder(mixes);
    if (made.isNotEmpty) unawaited(_write(all, made: made));
    return all;
  }

  /// Always the same order, however they were made.
  static Map<MixKind, Mix> _inOrder(Map<MixKind, Mix> mixes) => {
    for (final kind in MixKind.values)
      if (mixes.containsKey(kind)) kind: mixes[kind]!,
  };

  Mix? _make(
    List<Song> songs,
    DateTime now, {
    required MixKind kind,
    required int round,
    required Iterable<Mix> others,
    String? not,
  }) {
    final day = now.difference(DateTime(2024)).inHours ~/ 6;
    final seed =
        day * 1000 + round * 37 + kind.index * 311 + Random().nextInt(37);
    final chosen = pickMix(
      songs: songs,
      habits: ref.read(habitsProvider).songs,
      favourites: {...?ref.read(favouriteIdsProvider).value},
      now: now,
      seed: seed,
      kind: kind,
      recent: _recent?[kind] ?? const [],
      // (Your most loved songs are what they are.)
      elsewhere: kind == MixKind.loved
          ? const {}
          : {
              for (final mix in others)
                for (final s in mix.songs) s.id,
            },
    );
    if (chosen.isEmpty) return null;
    final picked = [for (final (song, _) in chosen) song];
    final counts = <MixWhy, int>{};
    for (final (_, why) in chosen) {
      counts[why] = (counts[why] ?? 0) + 1;
    }
    return Mix(
      slot: kind.slotAt(now),
      round: round,
      name: nameMix(picked, now, seed, not: not, kind: kind),
      songs: picked,
      part: DayPart.at(now),
      kind: kind,
      counts: counts,
    );
  }

  /// "New mix": other songs, and another name; the other mixes stay.
  /// false = there's too little to make one from (now).
  Future<bool> another(MixKind kind) async {
    final songs = ref.read(songsProvider).value;
    if (songs == null) return false;
    await _readRecent();
    if (!ref.mounted) return false;
    final mixes = state.value ?? const <MixKind, Mix>{};
    final old = mixes[kind];
    final mix = _make(
      songs,
      DateTime.now(),
      kind: kind,
      round: (old?.round ?? 0) + 1,
      not: old?.name,
      others: [
        for (final m in mixes.values)
          if (m.kind != kind) m,
      ],
    );
    if (mix == null) return false;
    final all = _inOrder({...mixes, kind: mix});
    state = AsyncData(all);
    await _write(all, made: [mix]);
    return true;
  }

  /// Keeps it as a normal playlist, which never changes by itself.
  Future<int?> save(MixKind kind) async {
    final mix = state.value?[kind];
    if (mix == null) return null;
    final id = await ref.read(databaseProvider).createPlaylistWith(mix.name, [
      for (final s in mix.songs) s.id,
    ]);
    if (!ref.mounted) return id;
    final mixes = state.value;
    // (Unless a new mix came in this very moment.)
    if (mixes == null || !identical(mixes[kind], mix)) return id;
    final all = _inOrder({
      ...mixes,
      kind: Mix(
        slot: mix.slot,
        round: mix.round,
        name: mix.name,
        songs: mix.songs,
        part: mix.part,
        playlistId: id,
        kind: mix.kind,
        counts: mix.counts,
      ),
    });
    state = AsyncData(all);
    await _write(all);
    return id;
  }

  /// Forget what was learned, and the mixes with it.
  Future<void> startOver() async {
    final db = ref.read(databaseProvider);
    await db.writeValue(_key, '');
    await db.writeValue(_oldKey, '');
    await db.writeValue(_recentKey, '');
    _recent = null;
    await ref.read(habitsProvider.notifier).forget();
    ref.invalidateSelf();
  }

  static Map<String, Object?> _toJson(Mix mix) => {
    'slot': mix.slot,
    'round': mix.round,
    'name': mix.name,
    'part': mix.part.name,
    'playlist': mix.playlistId,
    'kind': mix.kind.name,
    'counts': {for (final e in mix.counts.entries) e.key.name: e.value},
    'songs': [for (final s in mix.songs) s.id],
  };

  Future<Map<MixKind, Mix>> _read(List<Song> songs) async {
    try {
      final db = ref.read(databaseProvider);
      final byId = {for (final s in songs) s.id: s};
      final raw = await db.readValue(_key);
      if (raw != null) {
        if (raw.isEmpty) return const {};
        final mixes = <MixKind, Mix>{};
        for (final j in jsonDecode(raw) as List) {
          final mix = _fromJson(j as Map<String, dynamic>, byId);
          if (mix != null) mixes[mix.kind] = mix;
        }
        return _inOrder(mixes);
      }
      // The first time after an update: the one mix there was.
      final old = await db.readValue(_oldKey);
      if (old == null || old.isEmpty) return const {};
      final mix = _fromJson(jsonDecode(old) as Map<String, dynamic>, byId);
      return {if (mix != null) mix.kind: mix};
    } catch (e) {
      debugPrint('Mix: reading the last mixes failed: $e');
      return const {};
    }
  }

  /// null = none of its songs are here any more.
  static Mix? _fromJson(Map<String, dynamic> j, Map<int, Song> byId) {
    final kept = [
      for (final id in (j['songs'] as List).whereType<int>()) ?byId[id],
    ];
    if (kept.isEmpty) return null;
    // (Not there in a mix made before Ripple 1.0.17.)
    final kind = MixKind.values.asNameMap()[j['kind']] ?? MixKind.now;
    var slot = j['slot'] as String;
    // Up to 1.0.17 these had a part of the day too: "2026-12-24-night".
    if (kind != MixKind.now && slot.split('-').length > 3) {
      slot = slot.substring(0, slot.lastIndexOf('-'));
    }
    return Mix(
      slot: slot,
      round: j['round'] as int,
      name: j['name'] as String,
      part: DayPart.values.byName(j['part'] as String),
      playlistId: j['playlist'] as int?,
      kind: kind,
      counts: {
        if (j['counts'] case final Map<String, dynamic> counts)
          for (final why in MixWhy.values)
            if (counts[why.name] case final int n) why: n,
      },
      songs: kept,
    );
  }
}
