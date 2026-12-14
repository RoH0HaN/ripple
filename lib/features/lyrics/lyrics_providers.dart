import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../library/library_providers.dart';
import '../player/player_providers.dart';
import 'data/local_lyrics.dart';
import 'data/lyrics.dart';

/// Whether Ripple may read non-audio files (.lrc / .ttml).
final fileAccessProvider = AsyncNotifierProvider<FileAccess, bool>(FileAccess.new);

class FileAccess extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async => (await Permission.manageExternalStorage.status).isGranted;

  /// Opens Android's "All files access" page; resolves when the user comes back.
  Future<void> request() async {
    final status = await Permission.manageExternalStorage.request();
    state = AsyncData(status.isGranted);
  }
}

/// Lyrics for one song, found by its file path.
/// Re-runs automatically when file access is granted.
final lyricsProvider = FutureProvider.autoDispose.family<Lyrics?, String>((ref, path) async {
  final canRead = await ref.watch(fileAccessProvider.future);
  if (!canRead) return null;
  return loadLocalLyrics(path);
});

/// File path of the song that's playing right now (null if unknown).
/// .select → only rebuilds when the song id changes, not on every tick.
final currentSongPathProvider = Provider<String?>((ref) {
  final id = ref.watch(
    currentItemProvider.select((a) => a.value?.extras?['songId'] as int?),
  );
  if (id == null) return null;
  return ref.watch(songsByIdProvider)[id]?.path;
});