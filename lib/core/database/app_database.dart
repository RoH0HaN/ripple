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

@DriftDatabase(tables: [ResumePositions, KeyValues, Favourites])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'ripple'));

  /// Bump this when tables change, and add a migration (we'll do one in 2.3).
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    // Fresh install: create every table.
    onCreate: (m) => m.createAll(),
    // Existing install: add only what's new since its version.
    onUpgrade: (m, from, to) async {
      if (from < 2) await m.createTable(favourites);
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
}
