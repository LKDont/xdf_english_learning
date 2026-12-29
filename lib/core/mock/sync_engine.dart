import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../db/app_database.dart';
import '../db/database_providers.dart';
import 'mock_remote_client.dart';

/// 单次同步执行结果摘要。
class SyncSummary {
  const SyncSummary({
    required this.syncedCount,
    required this.conflictMergedCount,
    required this.remainingPendingCount,
    this.errorMessage,
  });

  final int syncedCount;
  final int conflictMergedCount;
  final int remainingPendingCount;
  final String? errorMessage;

  bool get isSuccess => errorMessage == null;
}

/// 离线同步出队与版本号 / LWW 冲突合并引擎（严格对齐技术方案 4.3 节）。
class SyncEngine {
  SyncEngine({required this.db, required this.remote});

  final AppDatabase db;
  final RemoteDataSource remote;

  /// 阅读进度领域语义冲突合并（当远端 `version > local.base_version` 时调用）：
  /// - `total_read_seconds` 取较大值（单调不回退）；
  /// - `is_completed` 取逻辑或（完读状态不丢失）；
  /// - `completed_at` 取两者非空中的最早完读时间；
  /// - `scroll_offset` / `anchor_paragraph_idx` 及未完读 `progress_ratio` 按 `last_read_at` 较新者胜出；
  /// - 若合并后已完读则 `progress_ratio = 1.0`；
  /// - `version = max(local.version, remote.version) + 1`。
  static RemoteReadingProgressPayload mergeReadingProgress({
    required RemoteReadingProgressPayload local,
    required RemoteReadingProgressPayload remote,
  }) {
    final mergedSeconds = math.max(
      local.totalReadSeconds,
      remote.totalReadSeconds,
    );
    final mergedCompleted = (local.isCompleted == 1 || remote.isCompleted == 1)
        ? 1
        : 0;

    final int? mergedCompletedAt;
    if (local.completedAt != null && remote.completedAt != null) {
      mergedCompletedAt = math.min(local.completedAt!, remote.completedAt!);
    } else {
      mergedCompletedAt = local.completedAt ?? remote.completedAt;
    }

    final localIsNewer = local.lastReadAt >= remote.lastReadAt;
    final positionWinner = localIsNewer ? local : remote;
    final mergedRatio = mergedCompleted == 1
        ? 1.0
        : positionWinner.progressRatio.clamp(0.0, 0.99);

    return RemoteReadingProgressPayload(
      userId: local.userId,
      articleId: local.articleId,
      progressRatio: mergedRatio,
      scrollOffset: positionWinner.scrollOffset,
      anchorParagraphIdx: positionWinner.anchorParagraphIdx,
      isCompleted: mergedCompleted,
      completedAt: mergedCompletedAt,
      totalReadSeconds: mergedSeconds,
      lastReadAt: math.max(local.lastReadAt, remote.lastReadAt),
      version: math.max(local.version, remote.version) + 1,
    );
  }

  /// 生词本时间戳 LWW + 软删除墓碑冲突合并：
  /// - 同一 `(user_id, normalized_word)` 按 `updated_at` 较新者胜出；
  /// - 软删除记录保留 `deleted_at` 墓碑，防止旧端离线数据复活已删除生词；
  /// - 若更新时间更新的记录为再收藏（`deleted_at == null`），则正确复活并清除墓碑；
  /// - `version = max(local.version, remote.version) + 1`。
  static RemoteVocabularyPayload mergeVocabulary({
    required RemoteVocabularyPayload local,
    required RemoteVocabularyPayload remote,
  }) {
    final winner = local.updatedAt >= remote.updatedAt ? local : remote;
    return RemoteVocabularyPayload(
      id: winner.id,
      userId: local.userId,
      word: winner.word,
      normalizedWord: local.normalizedWord,
      phonetic: winner.phonetic,
      meaning: winner.meaning,
      articleId: winner.articleId,
      paragraphIdx: winner.paragraphIdx,
      sentenceContext: winner.sentenceContext,
      createdAt: math.min(local.createdAt, remote.createdAt),
      updatedAt: winner.updatedAt,
      deletedAt: winner.deletedAt,
      version: math.max(local.version, remote.version) + 1,
    );
  }

  /// 查询指定用户当前待同步出队条数。
  Future<int> getPendingCount(String userId) {
    return db.countPendingSyncOutbox(userId);
  }

  /// 实时监听指定用户的待同步出队条数。
  Stream<int> watchPendingCount(String userId) {
    return db.watchPendingSyncCount(userId);
  }

  /// 立即执行指定用户的离线出队同步（遇到 401 时向上抛出 `UnauthorizedException`）。
  Future<SyncSummary> syncNow({
    required String userId,
    required String? token,
  }) async {
    if (userId.isEmpty) {
      return const SyncSummary(
        syncedCount: 0,
        conflictMergedCount: 0,
        remainingPendingCount: 0,
        errorMessage: '未登录，无法执行同步',
      );
    }

    final pendingRows =
        await (db.select(db.syncOutbox)
              ..where(
                (tbl) =>
                    tbl.userId.equals(userId) & tbl.status.equals('pending'),
              )
              ..orderBy(<OrderingTerm Function(SyncOutbox)>[
                (tbl) => OrderingTerm.asc(tbl.createdAt),
              ]))
            .get();

    if (pendingRows.isEmpty) {
      return const SyncSummary(
        syncedCount: 0,
        conflictMergedCount: 0,
        remainingPendingCount: 0,
      );
    }

    if (token == null || token.trim().isEmpty) {
      throw const UnauthorizedException('缺少登录凭证，请重新登录');
    }

    var syncedCount = 0;
    var conflictMergedCount = 0;

    for (final row in pendingRows) {
      try {
        final merged = switch (row.entityType) {
          'reading_progress' => await _syncProgressItem(row, token: token),
          'vocabulary' => await _syncVocabularyItem(row, token: token),
          _ => false,
        };

        await (db.update(db.syncOutbox)..where((tbl) => tbl.id.equals(row.id)))
            .write(const SyncOutboxCompanion(status: Value<String>('synced')));
        syncedCount++;
        if (merged) {
          conflictMergedCount++;
        }
      } on UnauthorizedException {
        rethrow;
      } on OfflineNetworkException catch (e) {
        final remaining = await getPendingCount(userId);
        return SyncSummary(
          syncedCount: syncedCount,
          conflictMergedCount: conflictMergedCount,
          remainingPendingCount: remaining,
          errorMessage: e.message,
        );
      } on Object catch (error) {
        await (db.update(
          db.syncOutbox,
        )..where((tbl) => tbl.id.equals(row.id))).write(
          SyncOutboxCompanion(retryCount: Value<int>(row.retryCount + 1)),
        );
        final remaining = await getPendingCount(userId);
        return SyncSummary(
          syncedCount: syncedCount,
          conflictMergedCount: conflictMergedCount,
          remainingPendingCount: remaining,
          errorMessage: '同步异常：$error',
        );
      }
    }

    final remaining = await getPendingCount(userId);
    return SyncSummary(
      syncedCount: syncedCount,
      conflictMergedCount: conflictMergedCount,
      remainingPendingCount: remaining,
    );
  }

  Future<bool> _syncProgressItem(
    SyncOutboxRecord row, {
    required String token,
  }) async {
    final localPayload = RemoteReadingProgressPayload.fromJson(
      Map<String, dynamic>.from(jsonDecode(row.payloadJson) as Map),
    );
    final response = await remote.syncReadingProgress(
      token: token,
      payload: localPayload,
      baseVersion: row.baseVersion,
    );

    if (!response.hadConflict) {
      await _writeSyncedProgress(localPayload);
      return false;
    }

    final merged = mergeReadingProgress(
      local: localPayload,
      remote: response.serverState,
    );
    await remote.syncReadingProgress(
      token: token,
      payload: merged,
      baseVersion: response.serverState.version,
    );
    await _writeSyncedProgress(merged);
    return true;
  }

  Future<void> _writeSyncedProgress(RemoteReadingProgressPayload state) {
    return db.upsertReadingProgress(
      userId: state.userId,
      articleId: state.articleId,
      progressRatio: state.progressRatio,
      scrollOffset: state.scrollOffset,
      anchorParagraphIdx: state.anchorParagraphIdx,
      isCompleted: state.isCompleted,
      completedAt: state.completedAt,
      totalReadSeconds: state.totalReadSeconds,
      lastReadAt: state.lastReadAt,
      version: state.version,
      syncStatus: 'synced',
    );
  }

  Future<bool> _syncVocabularyItem(
    SyncOutboxRecord row, {
    required String token,
  }) async {
    final localPayload = RemoteVocabularyPayload.fromJson(
      Map<String, dynamic>.from(jsonDecode(row.payloadJson) as Map),
    );
    final response = await remote.syncVocabulary(
      token: token,
      payload: localPayload,
      baseVersion: row.baseVersion,
    );

    if (!response.hadConflict) {
      await _writeSyncedVocabulary(localPayload);
      return false;
    }

    final merged = mergeVocabulary(
      local: localPayload,
      remote: response.serverState,
    );
    await remote.syncVocabulary(
      token: token,
      payload: merged,
      baseVersion: response.serverState.version,
    );
    await _writeSyncedVocabulary(merged);
    return true;
  }

  Future<void> _writeSyncedVocabulary(RemoteVocabularyPayload state) async {
    await db.customInsert(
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
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'synced')
      ON CONFLICT(user_id, normalized_word) DO UPDATE SET
        word = excluded.word,
        phonetic = excluded.phonetic,
        meaning = excluded.meaning,
        article_id = excluded.article_id,
        paragraph_idx = excluded.paragraph_idx,
        sentence_context = excluded.sentence_context,
        created_at = excluded.created_at,
        updated_at = excluded.updated_at,
        deleted_at = excluded.deleted_at,
        version = excluded.version,
        sync_status = 'synced'
      ''',
      variables: <Variable<Object>>[
        Variable.withString(state.id),
        Variable.withString(state.userId),
        Variable.withString(state.word),
        Variable.withString(state.normalizedWord),
        Variable.withString(state.phonetic),
        Variable.withString(state.meaning),
        Variable.withString(state.articleId),
        Variable.withInt(state.paragraphIdx),
        Variable.withString(state.sentenceContext),
        Variable.withInt(state.createdAt),
        Variable.withInt(state.updatedAt),
        state.deletedAt == null
            ? const Variable<Object>(null)
            : Variable.withInt(state.deletedAt!),
        Variable.withInt(state.version),
      ],
      updates: <TableInfo<Table, Object?>>{db.vocabulary},
    );
  }
}

final Provider<SyncEngine> syncEngineProvider = Provider<SyncEngine>((Ref ref) {
  return SyncEngine(
    db: ref.watch(appDatabaseProvider),
    remote: ref.watch(remoteDataSourceProvider),
  );
});

final StreamProvider<int> pendingSyncCountProvider = StreamProvider<int>((
  Ref ref,
) {
  final userId = ref.watch(authControllerProvider).session?.user.id ?? '';
  if (userId.isEmpty) {
    return Stream<int>.value(0);
  }
  return ref.watch(syncEngineProvider).watchPendingCount(userId);
});
