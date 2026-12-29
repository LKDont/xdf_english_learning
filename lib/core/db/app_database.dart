import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'app_database.g.dart';

/// 1. 本地用户表（Mock 鉴权）。
@DataClassName('UserRecord')
class Users extends Table {
  TextColumn get id => text()();
  TextColumn get email => text().unique()();
  TextColumn get passwordHash => text()();
  TextColumn get salt => text()();
  TextColumn get nickname => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 2. 文章表（支持列表元信息与正文按需缓存分离 + 版本号更新）。
@DataClassName('ArticleRecord')
class Articles extends Table {
  TextColumn get id => text()();
  TextColumn get title => text()();
  TextColumn get subtitle => text()();
  TextColumn get summary => text()();
  TextColumn get content => text().withDefault(const Constant<String>(''))();
  TextColumn get coverAsset => text()();
  TextColumn get category => text()();
  TextColumn get difficulty => text()();
  IntColumn get wordCount => integer()();
  IntColumn get estimatedMinutes => integer()();
  IntColumn get publishedAt => integer()();
  IntColumn get remoteVersion =>
      integer().withDefault(const Constant<int>(1))();
  IntColumn get cachedVersion =>
      integer().withDefault(const Constant<int>(0))();
  IntColumn get isCached => integer().withDefault(const Constant<int>(0))();
  IntColumn get cachedAt => integer().nullable()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 3. 阅读进度表（按 user_id + article_id 联合主键保证多账号隔离与幂等）。
@DataClassName('ReadingProgressRecord')
class ReadingProgress extends Table {
  @override
  String get tableName => 'reading_progress';

  TextColumn get userId => text()();
  TextColumn get articleId => text()();
  RealColumn get progressRatio =>
      real().withDefault(const Constant<double>(0.0))();
  RealColumn get scrollOffset =>
      real().withDefault(const Constant<double>(0.0))();
  IntColumn get anchorParagraphIdx =>
      integer().withDefault(const Constant<int>(0))();
  IntColumn get isCompleted => integer().withDefault(const Constant<int>(0))();
  IntColumn get completedAt => integer().nullable()();
  IntColumn get totalReadSeconds =>
      integer().withDefault(const Constant<int>(0))();
  IntColumn get lastReadAt => integer()();
  IntColumn get version => integer().withDefault(const Constant<int>(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant<String>('dirty'))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{userId, articleId};
}

/// 4. 生词本表（软删除 + `(user_id, normalized_word)` 唯一索引幂等）。
@DataClassName('VocabularyRecord')
class Vocabulary extends Table {
  @override
  String get tableName => 'vocabulary';

  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get word => text()();
  TextColumn get normalizedWord => text()();
  TextColumn get phonetic => text().withDefault(const Constant<String>(''))();
  TextColumn get meaning => text()();
  TextColumn get articleId => text()();
  IntColumn get paragraphIdx => integer().withDefault(const Constant<int>(0))();
  TextColumn get sentenceContext =>
      text().withDefault(const Constant<String>(''))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();
  IntColumn get deletedAt => integer().nullable()();
  IntColumn get version => integer().withDefault(const Constant<int>(1))();
  TextColumn get syncStatus =>
      text().withDefault(const Constant<String>('dirty'))();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// 5. 埋点事件队列表（event_id 主键保证幂等去重）。
@DataClassName('AnalyticsEventRecord')
class AnalyticsEvents extends Table {
  @override
  String get tableName => 'analytics_events';

  TextColumn get eventId => text()();
  TextColumn get eventName => text()();
  TextColumn get sessionId => text()();
  TextColumn get userId => text()();
  TextColumn get deviceId => text()();
  TextColumn get appVersion => text()();
  TextColumn get platform => text()();
  IntColumn get ts => integer()();
  IntColumn get isOffline => integer().withDefault(const Constant<int>(0))();
  TextColumn get payloadJson => text()();
  TextColumn get status =>
      text().withDefault(const Constant<String>('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant<int>(0))();
  IntColumn get nextRetryAt => integer().withDefault(const Constant<int>(0))();
  TextColumn get lastError => text().nullable()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{eventId};
}

/// 6. 离线变更同步出队表（v2 新增）。
@DataClassName('SyncOutboxRecord')
class SyncOutbox extends Table {
  @override
  String get tableName => 'sync_outbox';

  TextColumn get id => text()();
  TextColumn get userId => text()();
  TextColumn get entityType => text()();
  TextColumn get entityKey => text()();
  TextColumn get operation => text()();
  TextColumn get payloadJson => text()();
  IntColumn get baseVersion => integer()();
  TextColumn get status =>
      text().withDefault(const Constant<String>('pending'))();
  IntColumn get retryCount => integer().withDefault(const Constant<int>(0))();
  IntColumn get createdAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => <Column<Object>>{id};
}

/// ReadFlow 三端统一 SQLite 数据库（Android / iOS 原生 SQLite，Web 端 WASM + IndexedDB）。
@DriftDatabase(
  tables: <Type>[
    Users,
    Articles,
    ReadingProgress,
    Vocabulary,
    AnalyticsEvents,
    SyncOutbox,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openDefaultConnection());

  /// 仅供单元测试注入内存数据库（如 `NativeDatabase.memory()`）。
  AppDatabase.forTesting(super.e);

  static QueryExecutor _openDefaultConnection() {
    return driftDatabase(
      name: 'readflow_db',
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
      ),
    );
  }

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) async {
      await m.createAll();
      await _ensureIndexes();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 2) {
        await _migrateV1ToV2(m);
      }
      await _ensureIndexes();
    },
  );

  Future<void> _migrateV1ToV2(Migrator m) async {
    final existingTables = await customSelect(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ).get();
    final tableNames = existingTables
        .map((row) => row.read<String>('name'))
        .toSet();
    if (!tableNames.contains('sync_outbox')) {
      await m.createTable(syncOutbox);
    }

    final progressColumns = await customSelect(
      'PRAGMA table_info(reading_progress)',
    ).get();
    final columnNames = progressColumns
        .map((row) => row.read<String>('name'))
        .toSet();
    if (!columnNames.contains('anchor_paragraph_idx')) {
      await m.addColumn(readingProgress, readingProgress.anchorParagraphIdx);
    }
    if (!columnNames.contains('completed_at')) {
      await m.addColumn(readingProgress, readingProgress.completedAt);
    }
  }

  Future<void> _ensureIndexes() async {
    const indexStatements = <String>[
      'CREATE INDEX IF NOT EXISTS idx_articles_filter '
          'ON articles(category, difficulty, published_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_progress_user_recent '
          'ON reading_progress(user_id, last_read_at DESC)',
      'CREATE UNIQUE INDEX IF NOT EXISTS uniq_vocab_user_word '
          'ON vocabulary(user_id, normalized_word)',
      'CREATE INDEX IF NOT EXISTS idx_vocab_user_active '
          'ON vocabulary(user_id, deleted_at, created_at DESC)',
      'CREATE INDEX IF NOT EXISTS idx_events_dispatch '
          'ON analytics_events(status, next_retry_at, ts)',
      'CREATE INDEX IF NOT EXISTS idx_events_analysis '
          'ON analytics_events(event_name, ts)',
      'CREATE INDEX IF NOT EXISTS idx_outbox_pending '
          'ON sync_outbox(status, created_at)',
    ];
    for (final sql in indexStatements) {
      await customStatement(sql);
    }
  }

  /// 按 `(user_id, article_id)` 幂等写入或更新阅读进度。
  Future<void> upsertReadingProgress({
    required String userId,
    required String articleId,
    required double progressRatio,
    required double scrollOffset,
    int anchorParagraphIdx = 0,
    int isCompleted = 0,
    int? completedAt,
    int totalReadSeconds = 0,
    required int lastReadAt,
    int version = 1,
    String syncStatus = 'dirty',
  }) async {
    await into(readingProgress).insertOnConflictUpdate(
      ReadingProgressCompanion(
        userId: Value<String>(userId),
        articleId: Value<String>(articleId),
        progressRatio: Value<double>(progressRatio),
        scrollOffset: Value<double>(scrollOffset),
        anchorParagraphIdx: Value<int>(anchorParagraphIdx),
        isCompleted: Value<int>(isCompleted),
        completedAt: Value<int?>(completedAt),
        totalReadSeconds: Value<int>(totalReadSeconds),
        lastReadAt: Value<int>(lastReadAt),
        version: Value<int>(version),
        syncStatus: Value<String>(syncStatus),
      ),
    );
  }

  /// 幂等收藏生词：命中 `(user_id, normalized_word)` 唯一索引时自动更新并清除软删除标记。
  Future<void> upsertVocabulary({
    required String id,
    required String userId,
    required String word,
    String? normalizedWord,
    String phonetic = '',
    required String meaning,
    required String articleId,
    int paragraphIdx = 0,
    String sentenceContext = '',
    int? nowMs,
  }) async {
    final timestamp = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final normalized = (normalizedWord ?? word).trim().toLowerCase();

    await customInsert(
      '''
      INSERT INTO vocabulary (
        id,
        user_id,
        word,
        normalized_word,
        phonetic,
        meaning,
        article_id,
        paragraph_idx,
        sentence_context,
        created_at,
        updated_at,
        deleted_at,
        version,
        sync_status
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, 1, 'dirty')
      ON CONFLICT(user_id, normalized_word) DO UPDATE SET
        word = excluded.word,
        phonetic = excluded.phonetic,
        meaning = excluded.meaning,
        article_id = excluded.article_id,
        paragraph_idx = excluded.paragraph_idx,
        sentence_context = excluded.sentence_context,
        updated_at = excluded.updated_at,
        deleted_at = NULL,
        version = vocabulary.version + 1,
        sync_status = 'dirty'
      ''',
      variables: <Variable<Object>>[
        Variable.withString(id),
        Variable.withString(userId),
        Variable.withString(word),
        Variable.withString(normalized),
        Variable.withString(phonetic),
        Variable.withString(meaning),
        Variable.withString(articleId),
        Variable.withInt(paragraphIdx),
        Variable.withString(sentenceContext),
        Variable.withInt(timestamp),
        Variable.withInt(timestamp),
      ],
      updates: <TableInfo<Table, Object?>>{vocabulary},
    );
  }

  /// 软删除指定用户的生词记录，保留墓碑时间戳并递增版本号。
  Future<int> softDeleteVocabulary({
    required String userId,
    required String normalizedWord,
    int? deletedAtMs,
  }) async {
    final timestamp = deletedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    final normalized = normalizedWord.trim().toLowerCase();

    return customUpdate(
      '''
      UPDATE vocabulary
      SET deleted_at = ?,
          updated_at = ?,
          sync_status = 'dirty',
          version = version + 1
      WHERE user_id = ? AND normalized_word = ?
      ''',
      variables: <Variable<Object>>[
        Variable.withInt(timestamp),
        Variable.withInt(timestamp),
        Variable.withString(userId),
        Variable.withString(normalized),
      ],
      updates: <TableInfo<Table, Object?>>{vocabulary},
      updateKind: UpdateKind.update,
    );
  }

  /// 按 `event_id` 主键幂等写入埋点事件（重复事件自动忽略）。
  Future<int> insertAnalyticsEventIdempotent(
    AnalyticsEventsCompanion entry,
  ) async {
    return into(analyticsEvents).insert(entry, mode: InsertMode.insertOrIgnore);
  }

  /// 按需缓存文章正文并更新缓存状态与版本号。
  Future<int> cacheArticleContent({
    required String articleId,
    required String content,
    required int cachedVersion,
    int? cachedAtMs,
    int? remoteVersion,
  }) async {
    final timestamp = cachedAtMs ?? DateTime.now().millisecondsSinceEpoch;
    return (update(articles)..where((tbl) => tbl.id.equals(articleId))).write(
      ArticlesCompanion(
        content: Value<String>(content),
        isCached: const Value<int>(1),
        cachedVersion: Value<int>(cachedVersion),
        cachedAt: Value<int?>(timestamp),
        updatedAt: Value<int>(timestamp),
        remoteVersion: remoteVersion != null
            ? Value<int>(remoteVersion)
            : const Value<int>.absent(),
      ),
    );
  }

  /// 按 `(user_id, entity_type, entity_key)` 幂等入队或合并更新待同步变更。
  ///
  /// 若该实体已有 `pending` 记录，保留首次离线变更时的 `base_version` 以便联网同步时准确检测远端冲突。
  Future<void> enqueueSyncOutbox({
    required String id,
    required String userId,
    required String entityType,
    required String entityKey,
    required String operation,
    required String payloadJson,
    required int baseVersion,
    int? nowMs,
  }) async {
    final timestamp = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    await transaction(() async {
      final existing =
          await (select(syncOutbox)..where(
                (tbl) =>
                    tbl.userId.equals(userId) &
                    tbl.entityType.equals(entityType) &
                    tbl.entityKey.equals(entityKey) &
                    tbl.status.equals('pending'),
              ))
              .getSingleOrNull();

      if (existing != null) {
        await (update(
          syncOutbox,
        )..where((tbl) => tbl.id.equals(existing.id))).write(
          SyncOutboxCompanion(
            operation: Value<String>(operation),
            payloadJson: Value<String>(payloadJson),
            retryCount: const Value<int>(0),
            createdAt: Value<int>(timestamp),
          ),
        );
      } else {
        await into(syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: id,
            userId: userId,
            entityType: entityType,
            entityKey: entityKey,
            operation: operation,
            payloadJson: payloadJson,
            baseVersion: baseVersion,
            status: const Value<String>('pending'),
            retryCount: const Value<int>(0),
            createdAt: timestamp,
          ),
        );
      }
    });
  }

  /// 实时监听指定用户的待同步出队条数。
  Stream<int> watchPendingSyncCount(String userId) {
    if (userId.isEmpty) {
      return Stream<int>.value(0);
    }
    return customSelect(
      '''
      SELECT COUNT(*) AS cnt
      FROM sync_outbox
      WHERE user_id = ? AND status = 'pending'
      ''',
      variables: <Variable<Object>>[Variable.withString(userId)],
      readsFrom: <ResultSetImplementation<dynamic, dynamic>>{syncOutbox},
    ).watchSingle().map((QueryRow row) => row.read<int>('cnt'));
  }

  /// 查询指定用户的待同步出队条数。
  Future<int> countPendingSyncOutbox(String userId) async {
    if (userId.isEmpty) {
      return 0;
    }
    final row = await customSelect(
      '''
      SELECT COUNT(*) AS cnt
      FROM sync_outbox
      WHERE user_id = ? AND status = 'pending'
      ''',
      variables: <Variable<Object>>[Variable.withString(userId)],
    ).getSingle();
    return row.read<int>('cnt');
  }
}
