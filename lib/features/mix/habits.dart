import 'dart:async';
import 'dart:convert';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../player/player_providers.dart';
import 'mix_logic.dart';

/// What this phone has learned from your listening. It stays in Ripple's
/// own storage on the phone; nothing about it is ever sent anywhere.
@immutable
class Habits {
  const Habits({this.loaded = false, this.songs = const {}});
  final bool loaded;
  final Map<int, SongHabit> songs; // by song id
}

final habitsProvider = NotifierProvider<HabitsNotifier, Habits>(
  HabitsNotifier.new,
);

/// Listens to the player and notes which songs you really play and which
/// you skip. It only WATCHES: it never touches the player or the queue, so
/// playback, Listen Together and Jam don't notice it. Songs sent by a
/// partner or a Jam aren't in your library and aren't counted.
class HabitsNotifier extends Notifier<Habits> {
  static const _key = 'habits.songs';
  static const _keep = 4000; // songs remembered at most

  String? _itemId; // what's playing (any song, also a sent one)
  int? _songId; // its library id, if it has one
  Duration _needed = Duration.zero; // heard this long = a real play
  bool _counted = false;
  final _heard = Stopwatch(); // runs only while the music does
  Timer? _timer;

  @override
  Habits build() {
    final handler = ref.read(audioHandlerProvider);
    final subs = <StreamSubscription<Object?>>[
      handler.mediaItem.listen(_onItem),
      handler.player.playingStream.listen(_onPlaying),
    ];
    ref.onDispose(() {
      _timer?.cancel();
      for (final s in subs) {
        s.cancel();
      }
    });
    unawaited(_load());
    return const Habits();
  }

  Future<void> _load() async {
    final songs = <int, SongHabit>{};
    try {
      final raw = await ref.read(databaseProvider).readValue(_key);
      if (raw != null) {
        for (final e in (jsonDecode(raw) as Map<String, dynamic>).entries) {
          final id = int.tryParse(e.key);
          final habit = SongHabit.fromJson(e.value);
          if (id != null && habit != null) songs[id] = habit;
        }
      }
    } catch (e) {
      debugPrint('Mix: reading your habits failed: $e');
    }
    if (!ref.mounted) return;
    // Anything noted while this was loading wins.
    state = Habits(loaded: true, songs: {...songs, ...state.songs});
  }

  void _onItem(MediaItem? item) {
    if (item?.id == _itemId) return; // the same song (its cover arrived…)
    _finish();
    _itemId = item?.id;
    final id = item?.extras?['songId'];
    _songId = id is int ? id : null;
    // Half the song, but never more than 4 minutes.
    final half = (item?.duration ?? const Duration(minutes: 2)) ~/ 2;
    _needed = half > const Duration(minutes: 4)
        ? const Duration(minutes: 4)
        : half;
    _counted = false;
    _heard.reset();
    _onPlaying(ref.read(audioHandlerProvider).player.playing);
  }

  void _onPlaying(bool playing) {
    _timer?.cancel();
    if (playing) {
      _heard.start();
    } else {
      _heard.stop();
    }
    if (!playing || _counted || _songId == null) return;
    final left = _needed - _heard.elapsed;
    _timer = Timer(left.isNegative ? Duration.zero : left, () {
      final id = _songId;
      if (id == null || _counted) return;
      _counted = true;
      _note(id, (h) => h.played(DateTime.now()));
    });
  }

  /// The song is over or was changed: left within seconds = a skip.
  void _finish() {
    _timer?.cancel();
    _heard.stop();
    final id = _songId;
    final heard = _heard.elapsed;
    if (id == null || _counted) return;
    if (heard > const Duration(seconds: 1) &&
        heard < const Duration(seconds: 20)) {
      _note(id, (h) => h.skipped());
    }
  }

  void _note(int id, SongHabit Function(SongHabit h) change) {
    final songs = {...state.songs};
    songs[id] = change(songs[id] ?? const SongHabit());
    if (songs.length > _keep) {
      final oldest = songs.entries.reduce(
        (a, b) => b.value.lastPlayed < a.value.lastPlayed ? b : a,
      );
      songs.remove(oldest.key);
    }
    state = Habits(loaded: state.loaded, songs: songs);
    if (state.loaded) unawaited(_save());
  }

  Future<void> _save() async {
    try {
      await ref
          .read(databaseProvider)
          .writeValue(
            _key,
            jsonEncode({
              for (final e in state.songs.entries) '${e.key}': e.value.toJson(),
            }),
          );
    } catch (e) {
      debugPrint('Mix: saving your habits failed: $e');
    }
  }

  /// Songs got other numbers (song_keeper.dart): old → new.
  Future<void> renumber(Map<int, int> moves) {
    final songs = <int, SongHabit>{};
    for (final e in state.songs.entries) {
      final id = moves[e.key] ?? e.key;
      final there = songs[id];
      // Two copies became one song: keep the one you played more.
      if (there == null || there.plays < e.value.plays) songs[id] = e.value;
    }
    state = Habits(loaded: state.loaded, songs: songs);
    return _save();
  }

  /// "Start over": forget everything it learned.
  Future<void> forget() {
    state = const Habits(loaded: true);
    return _save();
  }
}
