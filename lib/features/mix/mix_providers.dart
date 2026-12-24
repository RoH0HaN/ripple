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

/// The mix of the moment.
@immutable
class Mix {
  const Mix({
    required this.slot,
    required this.round,
    required this.name,
    required this.songs,
    required this.part,
    this.playlistId,
  });
  final String slot; // which part of which day it's for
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

/// Your mix, or null while Ripple is still getting to know you. It stays the
/// same until the next part of the day (also after a restart), so it doesn't
/// change under your fingers.
final mixProvider = AsyncNotifierProvider<MixNotifier, Mix?>(MixNotifier.new);

class MixNotifier extends AsyncNotifier<Mix?> {
  static const _key = 'mix.now';

  @override
  Future<Mix?> build() async {
    // Rebuilds when the songs change, and once Ripple knows enough; not at
    // every song you play.
    final loadingSongs = ref.watch(songsProvider.future);
    final enough = ref.watch(mixKnowsProvider.select((n) => n >= kMixNeeds));
    final ready = ref.watch(habitsProvider.select((h) => h.loaded));

    // The next part of the day brings a new one.
    final now = DateTime.now();
    final timer = Timer(
      nextSlotAfter(now).difference(now) + const Duration(seconds: 1),
      ref.invalidateSelf,
    );
    ref.onDispose(timer.cancel);

    final songs = await loadingSongs;
    if (!ready || !ref.mounted) return null;

    final kept = await _read(songs);
    if (!ref.mounted) return null;
    if (kept != null && kept.slot == slotOf(now)) return kept;
    if (!enough) return null;
    final mix = _make(songs, now, round: 0, not: kept?.name);
    if (mix != null) unawaited(_write(mix));
    return mix;
  }

  Mix? _make(
    List<Song> songs,
    DateTime now, {
    required int round,
    String? not,
  }) {
    final day = now.difference(DateTime(2024)).inHours ~/ 6;
    final seed = day * 1000 + round * 37 + Random().nextInt(37);
    final picked = buildMix(
      songs: songs,
      habits: ref.read(habitsProvider).songs,
      favourites: {...?ref.read(favouriteIdsProvider).value},
      now: now,
      seed: seed,
    );
    if (picked.isEmpty) return null;
    return Mix(
      slot: slotOf(now),
      round: round,
      name: nameMix(picked, now, seed, not: not),
      songs: picked,
      part: DayPart.at(now),
    );
  }

  /// "New mix": other songs, and another name.
  Future<void> another() async {
    final old = state.value;
    final songs = ref.read(songsProvider).value;
    if (songs == null) return;
    final mix = _make(
      songs,
      DateTime.now(),
      round: (old?.round ?? 0) + 1,
      not: old?.name,
    );
    if (mix == null) return;
    state = AsyncData(mix);
    await _write(mix);
  }

  /// Keeps it as a normal playlist, which never changes by itself.
  Future<int?> save() async {
    final mix = state.value;
    if (mix == null) return null;
    final id = await ref.read(databaseProvider).createPlaylistWith(mix.name, [
      for (final s in mix.songs) s.id,
    ]);
    final saved = Mix(
      slot: mix.slot,
      round: mix.round,
      name: mix.name,
      songs: mix.songs,
      part: mix.part,
      playlistId: id,
    );
    // (Unless a new mix came in this very moment.)
    if (identical(state.value, mix)) state = AsyncData(saved);
    await _write(saved);
    return id;
  }

  /// Forget what was learned, and the mix with it.
  Future<void> startOver() async {
    await ref.read(databaseProvider).writeValue(_key, '');
    await ref.read(habitsProvider.notifier).forget();
    ref.invalidateSelf();
  }

  Future<void> _write(Mix mix) => ref
      .read(databaseProvider)
      .writeValue(
        _key,
        jsonEncode({
          'slot': mix.slot,
          'round': mix.round,
          'name': mix.name,
          'part': mix.part.name,
          'playlist': mix.playlistId,
          'songs': [for (final s in mix.songs) s.id],
        }),
      );

  Future<Mix?> _read(List<Song> songs) async {
    try {
      final raw = await ref.read(databaseProvider).readValue(_key);
      if (raw == null || raw.isEmpty) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final byId = {for (final s in songs) s.id: s};
      final kept = [
        for (final id in (j['songs'] as List).whereType<int>()) ?byId[id],
      ];
      if (kept.isEmpty) return null;
      return Mix(
        slot: j['slot'] as String,
        round: j['round'] as int,
        name: j['name'] as String,
        part: DayPart.values.byName(j['part'] as String),
        playlistId: j['playlist'] as int?,
        songs: kept,
      );
    } catch (e) {
      debugPrint('Mix: reading the last mix failed: $e');
      return null;
    }
  }
}
