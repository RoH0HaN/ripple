import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/database/database_provider.dart';
import '../../core/permissions/media_permission.dart';
import '../../core/utils/alphabet.dart';
import '../player/player_providers.dart';
import '../settings/settings_provider.dart';
import '../../core/database/app_database.dart';
import 'data/media_store_source.dart';
import 'data/collections.dart';
import 'data/song.dart';
import 'scroll_handle.dart' show ScrollHandle;
import 'song_keeper.dart';

enum MediaAccess { granted, denied, permanentlyDenied }

/// Whether Ripple may read the music on this phone.
/// AsyncNotifier = state that loads asynchronously (like a Future you can update).
class MediaAccessNotifier extends AsyncNotifier<MediaAccess> {
  @override
  Future<MediaAccess> build() async => await MediaPermission.isGranted()
      ? MediaAccess.granted
      : MediaAccess.denied;

  /// Tapped twice, or while Android's question is still open: that's the
  /// same question. (Asking again then is an error.) Static, because coming
  /// back from the question makes a new notifier.
  static Future<void>? _asking;
  Future<void> request() =>
      _asking ??= _request().whenComplete(() => _asking = null);

  Future<void> _request() async {
    final status = await MediaPermission.request();
    // Android 13+: allow the playback notification (optional, but needed for controls).
    if (status.isGranted) await Permission.notification.request();
    state = AsyncData(
      status.isGranted
          ? MediaAccess.granted
          : status.isPermanentlyDenied
          ? MediaAccess.permanentlyDenied
          : MediaAccess.denied,
    );
  }
}

final mediaAccessProvider =
    AsyncNotifierProvider<MediaAccessNotifier, MediaAccess>(
      MediaAccessNotifier.new,
    );

/// All songs on the phone, A to Z. Rescans when "Hide short audio" changes.
final songsProvider = FutureProvider<List<Song>>((ref) async {
  final hideShort = ref.watch(settingsProvider.select((s) => s.hideShortAudio));
  final songs = await MediaStoreSource.querySongs(
    minDuration: hideShort ? const Duration(seconds: 30) : Duration.zero,
  );
  return sortedByTitle(songs, (s) => s.title);
});

// ---------- Tabs ----------

enum LibraryTab {
  songs('Songs'),
  favourites('Favourites'),
  playlists('Playlists'),
  albums('Albums'),
  artists('Artists'),
  folders('Folders');

  const LibraryTab(this.label);
  final String label;
}

class LibraryTabNotifier extends Notifier<LibraryTab> {
  @override
  LibraryTab build() => LibraryTab.songs;
  void select(LibraryTab tab) => state = tab;
}

final libraryTabProvider = NotifierProvider<LibraryTabNotifier, LibraryTab>(
  LibraryTabNotifier.new,
);

// ---------- Search ----------

class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';
  void set(String query) => state = query;
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);

String _q(Ref ref) => ref.watch(searchQueryProvider).trim().toLowerCase();
List<Song> _all(Ref ref) => ref.watch(songsProvider).value ?? const [];

// ---------- Grouped + filtered lists ----------
// Each one recalculates only when the songs or the search text change.

final songSortProvider = Provider<SongSort>(
  (ref) => ref.watch(settingsProvider.select((s) => s.songSort)),
);

/// The Songs tab's songs, in the order you picked. (Everything else keeps
/// using A–Z.)
final sortedSongsProvider = Provider<List<Song>>(
  (ref) => switch (ref.watch(songSortProvider)) {
    SongSort.title => _all(ref),
    SongSort.added => newestFirst(_all(ref)),
  },
);

final filteredSongsProvider = Provider<List<Song>>((ref) {
  final q = _q(ref);
  final songs = ref.watch(sortedSongsProvider);
  if (q.isEmpty) return songs;
  return songs
      .where(
        (s) =>
            s.title.toLowerCase().contains(q) ||
            s.artist.toLowerCase().contains(q) ||
            s.album.toLowerCase().contains(q),
      )
      .toList();
});

/// The A–Z bar on the Songs tab: where each letter starts in the list.
/// null = no bar (searching, not in A–Z order, or too few songs to need one).
final songLettersProvider = Provider<List<int>?>((ref) {
  if (ref.watch(songSortProvider) != SongSort.title) return null;
  final songs = _all(ref);
  if (_q(ref).isNotEmpty || songs.length < 20) return null;
  return letterStarts(songs.map((s) => s.title));
});

/// A long list of songs without the A–Z bar gets a plain scroll handle.
final songHandleProvider = Provider<bool>(
  (ref) => switch (ref.watch(libraryTabProvider)) {
    LibraryTab.songs =>
      ref.watch(songLettersProvider) == null &&
          ref.watch(filteredSongsProvider).length >= ScrollHandle.fromSongs,
    LibraryTab.favourites =>
      ref.watch(favouriteSongsProvider).length >= ScrollHandle.fromSongs,
    _ => false,
  },
);

final albumsProvider = Provider<List<Album>>((ref) => groupAlbums(_all(ref)));
final artistsProvider = Provider<List<Artist>>(
  (ref) => groupArtists(_all(ref)),
);
final foldersProvider = Provider<List<Folder>>(
  (ref) => groupFolders(_all(ref)),
);

final filteredAlbumsProvider = Provider<List<Album>>((ref) {
  final q = _q(ref);
  final albums = ref.watch(albumsProvider);
  if (q.isEmpty) return albums;
  return albums
      .where(
        (a) =>
            a.title.toLowerCase().contains(q) ||
            a.artist.toLowerCase().contains(q),
      )
      .toList();
});

final filteredArtistsProvider = Provider<List<Artist>>((ref) {
  final q = _q(ref);
  final artists = ref.watch(artistsProvider);
  return q.isEmpty
      ? artists
      : artists.where((a) => a.name.toLowerCase().contains(q)).toList();
});

final filteredFoldersProvider = Provider<List<Folder>>((ref) {
  final q = _q(ref);
  final folders = ref.watch(foldersProvider);
  return q.isEmpty
      ? folders
      : folders.where((f) => f.path.toLowerCase().contains(q)).toList();
});

// ---------- Remembering ----------

final songsByIdProvider = Provider<Map<int, Song>>(
  (ref) => {for (final s in _all(ref)) s.id: s},
);

/// The long file you were last in, and where you stopped. Live from the database.
final continueListeningProvider =
    StreamProvider<({Song song, Duration position})?>((ref) {
      final db = ref.watch(databaseProvider);
      final byId = ref.watch(songsByIdProvider);
      return db.watchLatestResume().map((row) {
        final song = row == null ? null : byId[row.songId];
        if (row == null || song == null) return null;
        return (song: song, position: Duration(milliseconds: row.positionMs));
      });
    });

/// Runs ONCE when the songs first load: puts last session's queue back.
/// ref.read (not watch): a rescan or the "Hide short audio" switch must not
/// run it again, or it would reset whatever is playing.
final sessionRestoreProvider = FutureProvider<void>((ref) async {
  final songs = await ref.read(songsProvider.future);
  // First make sure the songs still have the numbers they had. (It never
  // fails; and however long it takes, your queue doesn't wait for it.)
  await ref
      .read(songKeeperProvider)
      .check()
      .timeout(const Duration(seconds: 3), onTimeout: () {});
  await ref.read(audioHandlerProvider).restoreLastSession(songs);
});

// ---------- Favourites ----------

final favouriteIdsProvider = StreamProvider<List<int>>(
  (ref) => ref.watch(databaseProvider).watchFavouriteIds(),
);

final favouriteSongsProvider = Provider<List<Song>>((ref) {
  final ids = ref.watch(favouriteIdsProvider).value ?? const [];
  final byId = ref.watch(songsByIdProvider);
  final q = _q(ref);
  final songs = [for (final id in ids) ?byId[id]];
  if (q.isEmpty) return songs;
  return songs
      .where(
        (s) =>
            s.title.toLowerCase().contains(q) ||
            s.artist.toLowerCase().contains(q),
      )
      .toList();
});

// ---------- Playlists ----------

final playlistsProvider = StreamProvider<List<Playlist>>(
  (ref) => ref.watch(databaseProvider).watchPlaylists(),
);

final playlistSongsProvider = StreamProvider<Map<int, List<int>>>(
  (ref) => ref.watch(databaseProvider).watchPlaylistSongs(),
);

/// How many songs you see in each playlist: like the playlist itself, only
/// the ones that are on the phone now.
final playlistCountsProvider = Provider<Map<int, int>>((ref) {
  final playlists = ref.watch(playlistSongsProvider).value ?? const {};
  final byId = ref.watch(songsByIdProvider);
  return {
    for (final p in playlists.entries)
      p.key: p.value.where(byId.containsKey).length,
  };
});

/// .family = one provider per playlist id: playlistEntriesProvider(5) etc.
final playlistEntriesProvider = StreamProvider.family<List<PlaylistEntry>, int>(
  (ref, playlistId) =>
      ref.watch(databaseProvider).watchPlaylistEntries(playlistId),
);
