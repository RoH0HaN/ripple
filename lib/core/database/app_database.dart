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

  /// Hearts these songs too; the first of them comes out on top.
  Future<void> addFavourites(List<int> songIds) => transaction(() async {
    final now = DateTime.now();
    final there = {for (final f in await select(favourites).get()) f.songId};
    for (final (i, songId) in songIds.indexed) {
      if (!there.add(songId)) continue;
      await into(favourites).insert(
        FavouritesCompanion(
          songId: Value(songId),
          // (Times are kept in whole seconds.)
          addedAt: Value(now.subtract(Duration(seconds: i))),
        ),
      );
    }
  });

  Future<void> removeFavourites(List<int> songIds) => transaction(() async {
    for (final id in songIds) {
      await (delete(favourites)..where((f) => f.songId.equals(id))).go();
    }
  });

  // ---------- Playlists ----------

  Stream<List<Playlist>> watchPlaylists() => (select(
    playlists,
  )..orderBy([(p) => OrderingTerm.desc(p.createdAt)])).watch();

  /// playlistId → the songs in it, also ones that aren't on the phone now.
  Stream<Map<int, List<int>>> watchPlaylistSongs() =>
      select(playlistEntries).watch().map((entries) {
        final songs = <int, List<int>>{};
        for (final e in entries) {
          (songs[e.playlistId] ??= []).add(e.songId);
        }
        return songs;
      });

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

  /// Adds these at the end, in this order. Songs that were already there are
  /// skipped. Returns how many were added.
  Future<int> addAllToPlaylist(int playlistId, List<int> songIds) =>
      transaction(() async {
        final entries = await (select(
          playlistEntries,
        )..where((e) => e.playlistId.equals(playlistId))).get();
        final there = {for (final e in entries) e.songId};
        var next = entries.fold(-1, (m, e) => e.position > m ? e.position : m);
        var added = 0;
        for (final songId in songIds) {
          if (!there.add(songId)) continue;
          next++;
          added++;
          await into(playlistEntries).insert(
            PlaylistEntriesCompanion.insert(
              playlistId: playlistId,
              songId: songId,
              position: next,
            ),
          );
        }
        return added;
      });

  Future<void> removePlaylistEntries(List<int> entryIds) =>
      transaction(() async {
        for (final id in entryIds) {
          await removePlaylistEntry(id);
        }
      });

  Future<void> removePlaylistEntry(int entryId) =>
      (delete(playlistEntries)..where((e) => e.id.equals(entryId))).go();

  // ---------- Songs with another number (song_keeper.dart) ----------

  /// The number of every song you saved something for.
  Future<Set<int>> savedSongIds() async {
    final rows = await customSelect(
      'SELECT song_id FROM favourites '
      'UNION SELECT song_id FROM playlist_entries '
      'UNION SELECT song_id FROM resume_positions',
    ).get();
    return {for (final r in rows) r.read<int>('song_id')};
  }

  /// Favourites and playlists as they are now, for a copy.
  Future<Map<String, Object>> savedSongs() async => {
    'at': DateTime.now().toIso8601String(),
    'favourites': [for (final f in await select(favourites).get()) f.songId],
    'playlists': [
      for (final e in await select(playlistEntries).get())
        [e.playlistId, e.songId, e.position],
    ],
  };

  /// Gives songs their new numbers: old → new. In two steps, by way of
  /// numbers nothing else uses, because one song's new number can be
  /// another one's old number.
  Future<void> renumberSongs(Map<int, int> moves) => transaction(() async {
    const between = -1000000000000;
    final all = moves.entries.toList();

    Future<void> run(
      String sql,
      List<int> values,
      TableInfo<Table, dynamic> table,
    ) => customUpdate(
      sql,
      variables: [for (final v in values) Variable.withInt(v)],
      updates: {table},
    );

    final single = <String, TableInfo<Table, dynamic>>{
      'favourites': favourites,
      'resume_positions': resumePositions,
      'lyrics_cache': lyricsCache,
    };
    for (final (i, e) in all.indexed) {
      final temp = between - i;
      for (final t in single.entries) {
        await run('UPDATE ${t.key} SET song_id = ? WHERE song_id = ?', [
          temp,
          e.key,
        ], t.value);
      }
      await run('UPDATE playlist_entries SET song_id = ? WHERE song_id = ?', [
        temp,
        e.key,
      ], playlistEntries);
    }
    for (final (i, e) in all.indexed) {
      final temp = between - i;
      for (final t in single.entries) {
        // Already there under its new number: that one stays.
        await run(
          'UPDATE OR IGNORE ${t.key} SET song_id = ? WHERE song_id = ?',
          [e.value, temp],
          t.value,
        );
        await run('DELETE FROM ${t.key} WHERE song_id = ?', [temp], t.value);
      }
      // The same for a song that is in that playlist twice now.
      await run(
        'DELETE FROM playlist_entries WHERE song_id = ? AND EXISTS '
        '(SELECT 1 FROM playlist_entries AS other '
        'WHERE other.playlist_id = playlist_entries.playlist_id '
        'AND other.song_id = ?)',
        [temp, e.value],
        playlistEntries,
      );
      await run('UPDATE playlist_entries SET song_id = ? WHERE song_id = ?', [
        e.value,
        temp,
      ], playlistEntries);
    }
  });

  Future<void> forgetAllLyrics() => delete(lyricsCache).go();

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
