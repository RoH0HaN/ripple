import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/database/database_provider.dart';
import '../mix/habits.dart';
import '../mix/mix_providers.dart';
import 'data/song_cards.dart';
import 'library_providers.dart';

final songKeeperProvider = Provider<SongKeeper>(SongKeeper.new);

/// Keeps your playlists, favourites, places in long files and habits with
/// the right songs when Android gives those songs other numbers (see
/// [SongCard]). Runs when the library was read, and shortly after a playlist
/// or favourite changed. Nearly always it only finds that all is well.
class SongKeeper {
  SongKeeper(this._ref);
  final Ref _ref;

  static const _cardsKey = 'songs.cards';
  static const _beforeKey = 'songs.before';

  Future<void> _running = Future.value();
  Timer? _soon;

  /// A playlist or favourite changed: note the new songs in a moment.
  void changed() {
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 2), check);
  }

  /// One check at a time. Never throws: if something goes wrong, everything
  /// stays as it was.
  Future<void> check() => _running = _running.then((_) async {
    try {
      await _check();
    } catch (e) {
      debugPrint('Library: checking your playlists failed: $e');
    }
  });

  Future<void> _check() async {
    // The habits use the same numbers: wait until they're read.
    for (var i = 0; !_ref.read(habitsProvider).loaded; i++) {
      if (i >= 50) return; // next time
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    final library = _ref.read(songsProvider).value;
    if (library == null || library.isEmpty) return;

    final db = _ref.read(databaseProvider);
    final habits = _ref.read(habitsProvider).songs.keys.toSet();
    // All or nothing: closed halfway, it's as if it never started.
    final match = await db.transaction(() async {
      final saved = await db.savedSongIds();
      final raw = await db.readValue(_cardsKey);
      final match = matchSongs(
        wanted: {...saved, ...habits},
        cards: readCards(raw),
        library: library,
      );
      final moves = {
        for (final e in match.moves.entries)
          if (saved.contains(e.key)) e.key: e.value,
      };
      if (moves.isNotEmpty) {
        // How it was, just in case.
        await db.writeValue(_beforeKey, jsonEncode(await db.savedSongs()));
        await db.renumberSongs(moves);
      }
      if (match.rebuilt) {
        // Lyrics can be fetched again; a wrong song's lyrics are worse.
        await db.forgetAllLyrics();
        await db.writeValue('last.queue', '[]');
        await db.writeValue('mix.now', '');
        await db.writeValue('mix.all', '');
        await db.writeValue('mix.recents', '');
      }
      final cards = writeCards(match.cards);
      if (cards != raw) await db.writeValue(_cardsKey, cards);
      return match;
    });
    if (match.moves.isEmpty) return;

    final aside = match.moves.values.where((id) => id < 0).length;
    debugPrint(
      'Library: ${match.moves.length - aside} songs found again under '
      'another number, $aside not on this phone (kept)'
      '${match.rebuilt ? '. Android numbered all songs anew' : ''}',
    );
    await _ref.read(habitsProvider.notifier).renumber(match.moves);
    if (match.rebuilt) _ref.invalidate(mixesProvider);
  }
}
