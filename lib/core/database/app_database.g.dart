// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $ResumePositionsTable extends ResumePositions
    with TableInfo<$ResumePositionsTable, ResumePosition> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ResumePositionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _songIdMeta = const VerificationMeta('songId');
  @override
  late final GeneratedColumn<int> songId = GeneratedColumn<int>(
    'song_id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [songId, positionMs, updatedAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'resume_positions';
  @override
  VerificationContext validateIntegrity(
    Insertable<ResumePosition> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('song_id')) {
      context.handle(
        _songIdMeta,
        songId.isAcceptableOrUnknown(data['song_id']!, _songIdMeta),
      );
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMsMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {songId};
  @override
  ResumePosition map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ResumePosition(
      songId: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}song_id'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $ResumePositionsTable createAlias(String alias) {
    return $ResumePositionsTable(attachedDatabase, alias);
  }
}

class ResumePosition extends DataClass implements Insertable<ResumePosition> {
  final int songId;
  final int positionMs;
  final DateTime updatedAt;
  const ResumePosition({
    required this.songId,
    required this.positionMs,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['song_id'] = Variable<int>(songId);
    map['position_ms'] = Variable<int>(positionMs);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  ResumePositionsCompanion toCompanion(bool nullToAbsent) {
    return ResumePositionsCompanion(
      songId: Value(songId),
      positionMs: Value(positionMs),
      updatedAt: Value(updatedAt),
    );
  }

  factory ResumePosition.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ResumePosition(
      songId: serializer.fromJson<int>(json['songId']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'songId': serializer.toJson<int>(songId),
      'positionMs': serializer.toJson<int>(positionMs),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  ResumePosition copyWith({
    int? songId,
    int? positionMs,
    DateTime? updatedAt,
  }) => ResumePosition(
    songId: songId ?? this.songId,
    positionMs: positionMs ?? this.positionMs,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  ResumePosition copyWithCompanion(ResumePositionsCompanion data) {
    return ResumePosition(
      songId: data.songId.present ? data.songId.value : this.songId,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ResumePosition(')
          ..write('songId: $songId, ')
          ..write('positionMs: $positionMs, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(songId, positionMs, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ResumePosition &&
          other.songId == this.songId &&
          other.positionMs == this.positionMs &&
          other.updatedAt == this.updatedAt);
}

class ResumePositionsCompanion extends UpdateCompanion<ResumePosition> {
  final Value<int> songId;
  final Value<int> positionMs;
  final Value<DateTime> updatedAt;
  const ResumePositionsCompanion({
    this.songId = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.updatedAt = const Value.absent(),
  });
  ResumePositionsCompanion.insert({
    this.songId = const Value.absent(),
    required int positionMs,
    required DateTime updatedAt,
  }) : positionMs = Value(positionMs),
       updatedAt = Value(updatedAt);
  static Insertable<ResumePosition> custom({
    Expression<int>? songId,
    Expression<int>? positionMs,
    Expression<DateTime>? updatedAt,
  }) {
    return RawValuesInsertable({
      if (songId != null) 'song_id': songId,
      if (positionMs != null) 'position_ms': positionMs,
      if (updatedAt != null) 'updated_at': updatedAt,
    });
  }

  ResumePositionsCompanion copyWith({
    Value<int>? songId,
    Value<int>? positionMs,
    Value<DateTime>? updatedAt,
  }) {
    return ResumePositionsCompanion(
      songId: songId ?? this.songId,
      positionMs: positionMs ?? this.positionMs,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (songId.present) {
      map['song_id'] = Variable<int>(songId.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ResumePositionsCompanion(')
          ..write('songId: $songId, ')
          ..write('positionMs: $positionMs, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }
}

class $KeyValuesTable extends KeyValues
    with TableInfo<$KeyValuesTable, KeyValue> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $KeyValuesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entryKeyMeta = const VerificationMeta(
    'entryKey',
  );
  @override
  late final GeneratedColumn<String> entryKey = GeneratedColumn<String>(
    'entry_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _entryValueMeta = const VerificationMeta(
    'entryValue',
  );
  @override
  late final GeneratedColumn<String> entryValue = GeneratedColumn<String>(
    'entry_value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [entryKey, entryValue];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'key_values';
  @override
  VerificationContext validateIntegrity(
    Insertable<KeyValue> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entry_key')) {
      context.handle(
        _entryKeyMeta,
        entryKey.isAcceptableOrUnknown(data['entry_key']!, _entryKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_entryKeyMeta);
    }
    if (data.containsKey('entry_value')) {
      context.handle(
        _entryValueMeta,
        entryValue.isAcceptableOrUnknown(data['entry_value']!, _entryValueMeta),
      );
    } else if (isInserting) {
      context.missing(_entryValueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entryKey};
  @override
  KeyValue map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return KeyValue(
      entryKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_key'],
      )!,
      entryValue: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_value'],
      )!,
    );
  }

  @override
  $KeyValuesTable createAlias(String alias) {
    return $KeyValuesTable(attachedDatabase, alias);
  }
}

class KeyValue extends DataClass implements Insertable<KeyValue> {
  final String entryKey;
  final String entryValue;
  const KeyValue({required this.entryKey, required this.entryValue});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entry_key'] = Variable<String>(entryKey);
    map['entry_value'] = Variable<String>(entryValue);
    return map;
  }

  KeyValuesCompanion toCompanion(bool nullToAbsent) {
    return KeyValuesCompanion(
      entryKey: Value(entryKey),
      entryValue: Value(entryValue),
    );
  }

  factory KeyValue.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return KeyValue(
      entryKey: serializer.fromJson<String>(json['entryKey']),
      entryValue: serializer.fromJson<String>(json['entryValue']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entryKey': serializer.toJson<String>(entryKey),
      'entryValue': serializer.toJson<String>(entryValue),
    };
  }

  KeyValue copyWith({String? entryKey, String? entryValue}) => KeyValue(
    entryKey: entryKey ?? this.entryKey,
    entryValue: entryValue ?? this.entryValue,
  );
  KeyValue copyWithCompanion(KeyValuesCompanion data) {
    return KeyValue(
      entryKey: data.entryKey.present ? data.entryKey.value : this.entryKey,
      entryValue: data.entryValue.present
          ? data.entryValue.value
          : this.entryValue,
    );
  }

  @override
  String toString() {
    return (StringBuffer('KeyValue(')
          ..write('entryKey: $entryKey, ')
          ..write('entryValue: $entryValue')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(entryKey, entryValue);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is KeyValue &&
          other.entryKey == this.entryKey &&
          other.entryValue == this.entryValue);
}

class KeyValuesCompanion extends UpdateCompanion<KeyValue> {
  final Value<String> entryKey;
  final Value<String> entryValue;
  final Value<int> rowid;
  const KeyValuesCompanion({
    this.entryKey = const Value.absent(),
    this.entryValue = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  KeyValuesCompanion.insert({
    required String entryKey,
    required String entryValue,
    this.rowid = const Value.absent(),
  }) : entryKey = Value(entryKey),
       entryValue = Value(entryValue);
  static Insertable<KeyValue> custom({
    Expression<String>? entryKey,
    Expression<String>? entryValue,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entryKey != null) 'entry_key': entryKey,
      if (entryValue != null) 'entry_value': entryValue,
      if (rowid != null) 'rowid': rowid,
    });
  }

  KeyValuesCompanion copyWith({
    Value<String>? entryKey,
    Value<String>? entryValue,
    Value<int>? rowid,
  }) {
    return KeyValuesCompanion(
      entryKey: entryKey ?? this.entryKey,
      entryValue: entryValue ?? this.entryValue,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entryKey.present) {
      map['entry_key'] = Variable<String>(entryKey.value);
    }
    if (entryValue.present) {
      map['entry_value'] = Variable<String>(entryValue.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('KeyValuesCompanion(')
          ..write('entryKey: $entryKey, ')
          ..write('entryValue: $entryValue, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  $AppDatabaseManager get managers => $AppDatabaseManager(this);
  late final $ResumePositionsTable resumePositions = $ResumePositionsTable(
    this,
  );
  late final $KeyValuesTable keyValues = $KeyValuesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    resumePositions,
    keyValues,
  ];
}

typedef $$ResumePositionsTableCreateCompanionBuilder =
    ResumePositionsCompanion Function({
      Value<int> songId,
      required int positionMs,
      required DateTime updatedAt,
    });
typedef $$ResumePositionsTableUpdateCompanionBuilder =
    ResumePositionsCompanion Function({
      Value<int> songId,
      Value<int> positionMs,
      Value<DateTime> updatedAt,
    });

class $$ResumePositionsTableFilterComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ResumePositionsTableOrderingComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get songId => $composableBuilder(
    column: $table.songId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ResumePositionsTableAnnotationComposer
    extends Composer<_$AppDatabase, $ResumePositionsTable> {
  $$ResumePositionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get songId =>
      $composableBuilder(column: $table.songId, builder: (column) => column);

  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);
}

class $$ResumePositionsTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $ResumePositionsTable,
          ResumePosition,
          $$ResumePositionsTableFilterComposer,
          $$ResumePositionsTableOrderingComposer,
          $$ResumePositionsTableAnnotationComposer,
          $$ResumePositionsTableCreateCompanionBuilder,
          $$ResumePositionsTableUpdateCompanionBuilder,
          (
            ResumePosition,
            BaseReferences<
              _$AppDatabase,
              $ResumePositionsTable,
              ResumePosition
            >,
          ),
          ResumePosition,
          PrefetchHooks Function()
        > {
  $$ResumePositionsTableTableManager(
    _$AppDatabase db,
    $ResumePositionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ResumePositionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ResumePositionsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ResumePositionsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> songId = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
              }) => ResumePositionsCompanion(
                songId: songId,
                positionMs: positionMs,
                updatedAt: updatedAt,
              ),
          createCompanionCallback:
              ({
                Value<int> songId = const Value.absent(),
                required int positionMs,
                required DateTime updatedAt,
              }) => ResumePositionsCompanion.insert(
                songId: songId,
                positionMs: positionMs,
                updatedAt: updatedAt,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ResumePositionsTable, ResumePosition>(table),
                  BaseReferences<
                    _$AppDatabase,
                    $ResumePositionsTable,
                    ResumePosition
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ResumePositionsTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $ResumePositionsTable,
      ResumePosition,
      $$ResumePositionsTableFilterComposer,
      $$ResumePositionsTableOrderingComposer,
      $$ResumePositionsTableAnnotationComposer,
      $$ResumePositionsTableCreateCompanionBuilder,
      $$ResumePositionsTableUpdateCompanionBuilder,
      (
        ResumePosition,
        BaseReferences<_$AppDatabase, $ResumePositionsTable, ResumePosition>,
      ),
      ResumePosition,
      PrefetchHooks Function()
    >;
typedef $$KeyValuesTableCreateCompanionBuilder = KeyValuesCompanion Function({
  required String entryKey,
  required String entryValue,
  Value<int> rowid,
});
typedef $$KeyValuesTableUpdateCompanionBuilder = KeyValuesCompanion Function({
  Value<String> entryKey,
  Value<String> entryValue,
  Value<int> rowid,
});

class $$KeyValuesTableFilterComposer
    extends Composer<_$AppDatabase, $KeyValuesTable> {
  $$KeyValuesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get entryKey => $composableBuilder(
    column: $table.entryKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get entryValue => $composableBuilder(
    column: $table.entryValue,
    builder: (column) => ColumnFilters(column),
  );
}

class $$KeyValuesTableOrderingComposer
    extends Composer<_$AppDatabase, $KeyValuesTable> {
  $$KeyValuesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get entryKey => $composableBuilder(
    column: $table.entryKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get entryValue => $composableBuilder(
    column: $table.entryValue,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$KeyValuesTableAnnotationComposer
    extends Composer<_$AppDatabase, $KeyValuesTable> {
  $$KeyValuesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get entryKey =>
      $composableBuilder(column: $table.entryKey, builder: (column) => column);

  GeneratedColumn<String> get entryValue => $composableBuilder(
    column: $table.entryValue,
    builder: (column) => column,
  );
}

class $$KeyValuesTableTableManager
    extends
        RootTableManager<
          _$AppDatabase,
          $KeyValuesTable,
          KeyValue,
          $$KeyValuesTableFilterComposer,
          $$KeyValuesTableOrderingComposer,
          $$KeyValuesTableAnnotationComposer,
          $$KeyValuesTableCreateCompanionBuilder,
          $$KeyValuesTableUpdateCompanionBuilder,
          (KeyValue, BaseReferences<_$AppDatabase, $KeyValuesTable, KeyValue>),
          KeyValue,
          PrefetchHooks Function()
        > {
  $$KeyValuesTableTableManager(_$AppDatabase db, $KeyValuesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$KeyValuesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$KeyValuesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$KeyValuesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entryKey = const Value.absent(),
                Value<String> entryValue = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => KeyValuesCompanion(
                entryKey: entryKey,
                entryValue: entryValue,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entryKey,
                required String entryValue,
                Value<int> rowid = const Value.absent(),
              }) => KeyValuesCompanion.insert(
                entryKey: entryKey,
                entryValue: entryValue,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$KeyValuesTable, KeyValue>(table),
                  BaseReferences<_$AppDatabase, $KeyValuesTable, KeyValue>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$KeyValuesTableProcessedTableManager =
    ProcessedTableManager<
      _$AppDatabase,
      $KeyValuesTable,
      KeyValue,
      $$KeyValuesTableFilterComposer,
      $$KeyValuesTableOrderingComposer,
      $$KeyValuesTableAnnotationComposer,
      $$KeyValuesTableCreateCompanionBuilder,
      $$KeyValuesTableUpdateCompanionBuilder,
      (KeyValue, BaseReferences<_$AppDatabase, $KeyValuesTable, KeyValue>),
      KeyValue,
      PrefetchHooks Function()
    >;

class $AppDatabaseManager {
  final _$AppDatabase _db;
  $AppDatabaseManager(this._db);
  $$ResumePositionsTableTableManager get resumePositions =>
      $$ResumePositionsTableTableManager(_db, _db.resumePositions);
  $$KeyValuesTableTableManager get keyValues =>
      $$KeyValuesTableTableManager(_db, _db.keyValues);
}
