import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

// drift generates this file (Step 3). Errors until then are expected.
part 'app_database.g.dart';

/// Where you stopped in long files (mixes, podcasts, audiobooks).
class ResumePositions extends Table {
  IntColumn get songId => integer()();
  IntColumn get positionMs => integer()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {songId};
}

/// A small key/value store: last queue, last position (later: settings).
class KeyValues extends Table {
  TextColumn get entryKey => text()();
  TextColumn get entryValue => text()();

  @override
  Set<Column> get primaryKey => {entryKey};
}

/// Songs you've hearted.
class Favourites extends Table {
  IntColumn get songId => integer()();
  DateTimeColumn get addedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {songId};
}

class Playlists extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get name => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// One song in one playlist. `position` keeps the order.
class PlaylistEntries extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get playlistId => integer()();
  IntColumn get songId => integer()();
  IntColumn get position => integer()();
}

/// Lyrics fetched from LRCLIB. content '' = LRCLIB had nothing.
class LyricsCache extends Table {
  IntColumn get songId => integer()();
  TextColumn get content => text()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {songId};
}

@DriftDatabase(
  tables: [
    ResumePositions,
    KeyValues,
    Favourites,
    Playlists,
    PlaylistEntries,
    LyricsCache,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'ripple'));

  /// Bump this when tables change, and add a migration (we'll do one in 2.3).
  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(favourites);
      if (from < 3) {
        await m.createTable(playlists);
        await m.createTable(playlistEntries);
      }
      if (from < 4) {
        await m.createTable(lyricsCache);
      }
    },
  );

  // ---------- Resume positions ----------

  Future<Duration?> resumePositionFor(int songId) async {
    final row = await (select(
      resumePositions,
    )..where((r) => r.songId.equals(songId))).getSingleOrNull();
    return row == null ? null : Duration(milliseconds: row.positionMs);
  }

  Future<void> saveResumePosition(int songId, Duration position) =>
      into(resumePositions).insertOnConflictUpdate(
        ResumePositionsCompanion(
          songId: Value(songId),
          positionMs: Value(position.inMilliseconds),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> clearResumePosition(int songId) =>
      (delete(resumePositions)..where((r) => r.songId.equals(songId))).go();

  /// A live stream: emits again whenever the table changes.
  Stream<ResumePosition?> watchLatestResume() =>
      (select(resumePositions)
            ..orderBy([(r) => OrderingTerm.desc(r.updatedAt)])
            ..limit(1))
          .watchSingleOrNull();

  // ---------- Key/values ----------

  Future<String?> readValue(String key) async {
    final row = await (select(
      keyValues,
    )..where((k) => k.entryKey.equals(key))).getSingleOrNull();
    return row?.entryValue;
  }

  Future<void> writeValue(String key, String value) => into(keyValues)
      .insertOnConflictUpdate(
        KeyValuesCompanion(entryKey: Value(key), entryValue: Value(value)),
      );

  // ---------- Favourites ----------

  /// Favourite song ids, newest first. Live.
  Stream<List<int>> watchFavouriteIds() =>
      (select(favourites)..orderBy([(f) => OrderingTerm.desc(f.addedAt)]))
          .map((f) => f.songId)
          .watch();

  Future<void> toggleFavourite(int songId) => transaction(() async {
    final existing = await (select(
      favourites,
    )..where((f) => f.songId.equals(songId))).getSingleOrNull();
    if (existing != null) {
      await (delete(favourites)..where((f) => f.songId.equals(songId))).go();
    } else {
      await into(favourites).insert(
        FavouritesCompanion(
          songId: Value(songId),
          addedAt: Value(DateTime.now()),
        ),
      );
    }
  });

  // ---------- Playlists ----------

  Stream<List<Playlist>> watchPlaylists() => (select(
    playlists,
  )..orderBy([(p) => OrderingTerm.desc(p.createdAt)])).watch();

  /// playlistId → number of songs. A raw SQL query: drift lets you write SQL
  /// when it's simpler, and still keeps it live via `readsFrom`.
  Stream<Map<int, int>> watchPlaylistCounts() =>
      customSelect(
        'SELECT playlist_id, COUNT(*) AS n FROM playlist_entries GROUP BY playlist_id',
        readsFrom: {playlistEntries},
      ).watch().map(
        (rows) => {
          for (final r in rows) r.read<int>('playlist_id'): r.read<int>('n'),
        },
      );

  Stream<List<PlaylistEntry>> watchPlaylistEntries(int playlistId) =>
      (select(playlistEntries)
            ..where((e) => e.playlistId.equals(playlistId))
            ..orderBy([(e) => OrderingTerm.asc(e.position)]))
          .watch();

  Future<int> createPlaylist(String name) => into(playlists)
      .insert(PlaylistsCompanion.insert(name: name, createdAt: DateTime.now()));

  /// A new playlist with songs in it, all or nothing.
  Future<int> createPlaylistWith(String name, List<int> songIds) =>
      transaction(() async {
        final id = await createPlaylist(name);
        for (final (i, songId) in songIds.indexed) {
          await into(playlistEntries).insert(
            PlaylistEntriesCompanion.insert(
              playlistId: id,
              songId: songId,
              position: i,
            ),
          );
        }
        return id;
      });

  Future<void> renamePlaylist(int id, String name) =>
      (update(playlists)..where((p) => p.id.equals(id))).write(
        PlaylistsCompanion(name: Value(name)),
      );

  Future<void> deletePlaylist(int id) => transaction(() async {
    await (delete(playlistEntries)..where((e) => e.playlistId.equals(id))).go();
    await (delete(playlists)..where((p) => p.id.equals(id))).go();
  });

  /// Adds a song at the end. Returns false if it was already there.
  Future<bool> addToPlaylist(int playlistId, int songId) =>
      transaction(() async {
        final exists =
            await (select(playlistEntries)..where(
                  (e) =>
                      e.playlistId.equals(playlistId) & e.songId.equals(songId),
                ))
                .getSingleOrNull();
        if (exists != null) return false;

        final next = await customSelect(
          'SELECT COALESCE(MAX(position), -1) + 1 AS next '
          'FROM playlist_entries WHERE playlist_id = ?',
          variables: [Variable.withInt(playlistId)],
          readsFrom: {playlistEntries},
        ).getSingle();

        await into(playlistEntries).insert(
          PlaylistEntriesCompanion.insert(
            playlistId: playlistId,
            songId: songId,
            position: next.read<int>('next'),
          ),
        );
        return true;
      });

  Future<void> removePlaylistEntry(int entryId) =>
      (delete(playlistEntries)..where((e) => e.id.equals(entryId))).go();

  // ---------- Lyrics cache ----------

  Future<LyricsCacheData?> cachedLyrics(int songId) => (select(
    lyricsCache,
  )..where((t) => t.songId.equals(songId))).getSingleOrNull();

  Future<void> saveLyrics(int songId, String content) =>
      into(lyricsCache).insertOnConflictUpdate(
        LyricsCacheCompanion(
          songId: Value(songId),
          content: Value(content),
          fetchedAt: Value(DateTime.now()),
        ),
      );
  Future<void> forgetLyrics(int songId) =>
      (delete(lyricsCache)..where((t) => t.songId.equals(songId))).go();
}
