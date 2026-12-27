import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/database/database_provider.dart';
import '../library/library_providers.dart';
import '../player/player_providers.dart';
import 'data/local_lyrics.dart';
import 'data/lrc_parser.dart';
import 'data/lrclib.dart';
import 'data/lyrics.dart';

/// Whether Ripple may read non-audio files (.lrc / .ttml).
final fileAccessProvider = AsyncNotifierProvider<FileAccess, bool>(
  FileAccess.new,
);

class FileAccess extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async =>
      (await Permission.manageExternalStorage.status).isGranted;

  // Tapped twice: the same question, not a second one.
  static Future<void>? _asking;
  Future<void> request() =>
      _asking ??= _request().whenComplete(() => _asking = null);

  Future<void> _request() async {
    final status = await Permission.manageExternalStorage.request();
    state = AsyncData(status.isGranted);
  }
}

/// Lyrics for one song: local file → saved copy → LRCLIB online.
final lyricsProvider = FutureProvider.autoDispose.family<Lyrics?, int>((
  ref,
  songId,
) async {
  // Watch everything first, before any await
  final song = ref.watch(songsByIdProvider)[songId];
  final access = ref.watch(fileAccessProvider.future);
  final db = ref.watch(databaseProvider);
  if (song == null) return null;

  // 1. Files next to the song
  if (await access) {
    final local = await loadLocalLyrics(song.path);
    if (local != null) return local;
  }

  // 2. Saved from an earlier online lookup
  final cached = await db.cachedLyrics(songId);
  if (cached != null) {
    if (cached.content.isNotEmpty) {
      return parseLrc(cached.content, source: 'lrclib');
    }
    final age = DateTime.now().difference(cached.fetchedAt);
    if (age < const Duration(days: 7)) {
      return null; // checked recently, nothing there
    }
  }

  // 3. Online
  try {
    final text = await fetchFromLrclib(
      title: song.title,
      artist: song.artist,
      album: song.album,
      duration: song.duration,
    );
    await db.saveLyrics(songId, text);
    return text.isEmpty ? null : parseLrc(text, source: 'lrclib');
  } catch (e) {
    debugPrint('Lyrics: LRCLIB lookup failed → $e');
    return null; // offline or LRCLIB down → try again next time
  }
});

/// Lyrics for a song your partner sent (Listen Together). It isn't in your
/// library, so: the .ttml / .lrc that came with it, else LRCLIB by name.
final remoteLyricsProvider = FutureProvider.autoDispose
    .family<
      Lyrics?,
      ({String path, String title, String artist, int durationMs})
    >((ref, song) async {
      final local = await loadLocalLyrics(song.path);
      if (local != null) return local;
      try {
        final text = await fetchFromLrclib(
          title: song.title,
          artist: song.artist.isEmpty ? 'Unknown artist' : song.artist,
          album: 'Unknown album',
          duration: Duration(milliseconds: song.durationMs),
        );
        return text.isEmpty ? null : parseLrc(text, source: 'lrclib');
      } catch (e) {
        debugPrint('Lyrics: LRCLIB lookup failed → $e');
        return null;
      }
    });

/// Id of the song playing right now (null if unknown).
final currentSongIdProvider = Provider<int?>(
  (ref) => ref.watch(
    currentItemProvider.select((a) => a.value?.extras?['songId'] as int?),
  ),
);
