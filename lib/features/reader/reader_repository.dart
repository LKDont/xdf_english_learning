import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/db/app_database.dart';
import '../../core/db/database_providers.dart';
import '../../core/mock/mock_remote_client.dart';
import '../auth/auth_providers.dart';
import 'reader_models.dart';

/// 文章详情按需缓存、版本升级更新、阅读进度防丢落库与完读打卡仓库。
class ReaderRepository {
  ReaderRepository({
    required this.db,
    required this.remote,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  static const String offlineUncachedTip = '当前处于离线模式，该文章尚未缓存正文，联网打开后即可离线阅读';

  final AppDatabase db;
  final RemoteDataSource remote;
  final Uuid _uuid;
  final DateTime Function() _clock;
  final Map<String, Future<void>> _pendingSaves = <String, Future<void>>{};

  /// 等待所有在途阅读进度落库完成，防止刚退出阅读页后列表刷新或立即重进读到旧进度。
  Future<void> awaitPendingSaves({String? userId, String? articleId}) async {
    if (userId != null && articleId != null) {
      final key = '$userId:$articleId';
      while (_pendingSaves.containsKey(key)) {
        try {
          await _pendingSaves[key];
        } on Object {
          break;
        }
      }
      return;
    }
    while (_pendingSaves.isNotEmpty) {
      final snapshot = _pendingSaves.values.toList(growable: false);
      try {
        await Future.wait<void>(snapshot);
      } on Object {
        break;
      }
    }
  }

  /// 加载文章详情：缓存命中优先、在线按需拉取/版本更新、离线未缓存优雅降级。
  Future<ReaderArticlePayload> loadArticleForReading({
    required String articleId,
    required String userId,
    required String? token,
    required bool isOffline,
    List<String>? orderedArticleIds,
  }) async {
    if (userId.isNotEmpty) {
      await awaitPendingSaves(userId: userId, articleId: articleId);
    }
    final localArticle = await (db.select(
      db.articles,
    )..where((tbl) => tbl.id.equals(articleId))).getSingleOrNull();
    if (localArticle == null) {
      return const ReaderArticlePayload(status: ArticleLoadStatus.notFound);
    }

    final neighbors = await _resolveNeighbors(
      articleId: articleId,
      orderedArticleIds: orderedArticleIds,
    );
    final progress = await _findProgress(userId: userId, articleId: articleId);

    final hasLocalCache =
        localArticle.isCached == 1 && localArticle.content.trim().isNotEmpty;
    final needsRemoteUpgrade =
        !hasLocalCache ||
        localArticle.remoteVersion > localArticle.cachedVersion;

    // 1. 缓存命中优先（本地已缓存且版本最新，或处于离线模式且本地有缓存）
    if (hasLocalCache && (!needsRemoteUpgrade || isOffline)) {
      return ReaderArticlePayload(
        status: ArticleLoadStatus.readyFromCache,
        article: localArticle,
        progress: progress,
        prevArticleId: neighbors.$1,
        nextArticleId: neighbors.$2,
      );
    }

    // 2. 离线且本地未缓存 -> 返回友好离线空状态
    if (isOffline || token == null || token.trim().isEmpty) {
      if (hasLocalCache) {
        return ReaderArticlePayload(
          status: ArticleLoadStatus.readyFromCache,
          article: localArticle,
          progress: progress,
          prevArticleId: neighbors.$1,
          nextArticleId: neighbors.$2,
        );
      }
      return ReaderArticlePayload(
        status: ArticleLoadStatus.offlineUncached,
        article: localArticle,
        progress: progress,
        prevArticleId: neighbors.$1,
        nextArticleId: neighbors.$2,
        offlineMessage: offlineUncachedTip,
      );
    }

    // 3. 在线按需拉取正文或版本升级更新（完整保留用户阅读进度与生词）
    try {
      final detail = await remote.fetchArticleDetail(
        token: token,
        articleId: articleId,
      );
      await db.cacheArticleContent(
        articleId: articleId,
        content: detail.content,
        cachedVersion: detail.remoteVersion,
        remoteVersion: detail.remoteVersion,
        cachedAtMs: _clock().millisecondsSinceEpoch,
      );
      final refreshed = await (db.select(
        db.articles,
      )..where((tbl) => tbl.id.equals(articleId))).getSingle();

      return ReaderArticlePayload(
        status: ArticleLoadStatus.readyFromRemote,
        article: refreshed,
        progress: progress,
        prevArticleId: neighbors.$1,
        nextArticleId: neighbors.$2,
      );
    } on OfflineNetworkException {
      if (hasLocalCache) {
        return ReaderArticlePayload(
          status: ArticleLoadStatus.readyFromCache,
          article: localArticle,
          progress: progress,
          prevArticleId: neighbors.$1,
          nextArticleId: neighbors.$2,
        );
      }
      return ReaderArticlePayload(
        status: ArticleLoadStatus.offlineUncached,
        article: localArticle,
        progress: progress,
        prevArticleId: neighbors.$1,
        nextArticleId: neighbors.$2,
        offlineMessage: offlineUncachedTip,
      );
    }
  }

  /// 检查指定文章是否已在本地缓存正文（用于离线上下篇切换前友好提示）。
  Future<bool> isArticleCached(String articleId) async {
    final row = await (db.select(
      db.articles,
    )..where((tbl) => tbl.id.equals(articleId))).getSingleOrNull();
    return row != null && row.isCached == 1 && row.content.trim().isNotEmpty;
  }

  /// 增量保存阅读进度：未点击「阅读完成」前严格锁定上限 `0.99`，已完读文章不回退完读状态。
  /// 同 `(userId, articleId)` 串行排队落库，避免退出与快速重进之间的读写竞态。
  Future<ReadingProgressRecord> saveProgress({
    required String userId,
    required String articleId,
    required double progressRatio,
    required double scrollOffset,
    required int anchorParagraphIdx,
    required int totalReadSeconds,
  }) {
    final key = '$userId:$articleId';
    final previous = _pendingSaves[key];
    final future = () async {
      if (previous != null) {
        try {
          await previous;
        } on Object {
          // 忽略前序异常，继续落库最新进度
        }
      }
      return _saveProgressInternal(
        userId: userId,
        articleId: articleId,
        progressRatio: progressRatio,
        scrollOffset: scrollOffset,
        anchorParagraphIdx: anchorParagraphIdx,
        totalReadSeconds: totalReadSeconds,
      );
    }();
    final tracked = future.then<void>((_) {});
    _pendingSaves[key] = tracked;
    tracked.whenComplete(() {
      if (identical(_pendingSaves[key], tracked)) {
        _pendingSaves.remove(key);
      }
    });
    return future;
  }

  Future<ReadingProgressRecord> _saveProgressInternal({
    required String userId,
    required String articleId,
    required double progressRatio,
    required double scrollOffset,
    required int anchorParagraphIdx,
    required int totalReadSeconds,
  }) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    final existing = await _findProgress(userId: userId, articleId: articleId);

    final alreadyCompleted = (existing?.isCompleted ?? 0) == 1;
    final effectiveRatio = alreadyCompleted
        ? 1.0
        : progressRatio.clamp(0.0, 0.99);
    final effectiveSeconds =
        existing != null && existing.totalReadSeconds > totalReadSeconds
        ? existing.totalReadSeconds
        : totalReadSeconds;
    final baseVersion = existing?.version ?? 0;
    final nextVersion = baseVersion + 1;

    await db.upsertReadingProgress(
      userId: userId,
      articleId: articleId,
      progressRatio: effectiveRatio,
      scrollOffset: scrollOffset < 0 ? 0.0 : scrollOffset,
      anchorParagraphIdx: anchorParagraphIdx < 0 ? 0 : anchorParagraphIdx,
      isCompleted: alreadyCompleted ? 1 : 0,
      completedAt: existing?.completedAt,
      totalReadSeconds: effectiveSeconds < 0 ? 0 : effectiveSeconds,
      lastReadAt: nowMs,
      version: nextVersion,
      syncStatus: 'dirty',
    );

    final saved = (await _findProgress(userId: userId, articleId: articleId))!;
    await _enqueueProgressSync(saved, baseVersion: baseVersion, nowMs: nowMs);
    return saved;
  }

  /// 主动点击「阅读完成」：置 `progress_ratio = 1.0`、`is_completed = 1`，
  /// 首次完读写入 `completed_at`（重复点击不覆盖），并返回完读庆祝汇总。
  Future<CompletionSummary> markArticleCompleted({
    required String userId,
    required String articleId,
    required double scrollOffset,
    required int anchorParagraphIdx,
    required int totalReadSeconds,
    required int sessionReadSeconds,
    String? nextArticleId,
  }) async {
    final now = _clock();
    final nowMs = now.millisecondsSinceEpoch;
    final existing = await _findProgress(userId: userId, articleId: articleId);

    final isFirstCompletion = existing?.completedAt == null;
    final completedAt = existing?.completedAt ?? nowMs;
    final effectiveSeconds =
        existing != null && existing.totalReadSeconds > totalReadSeconds
        ? existing.totalReadSeconds
        : totalReadSeconds;
    final baseVersion = existing?.version ?? 0;
    final nextVersion = baseVersion + 1;

    await db.upsertReadingProgress(
      userId: userId,
      articleId: articleId,
      progressRatio: 1.0,
      scrollOffset: scrollOffset < 0 ? 0.0 : scrollOffset,
      anchorParagraphIdx: anchorParagraphIdx < 0 ? 0 : anchorParagraphIdx,
      isCompleted: 1,
      completedAt: completedAt,
      totalReadSeconds: effectiveSeconds < 0 ? 0 : effectiveSeconds,
      lastReadAt: nowMs,
      version: nextVersion,
      syncStatus: 'dirty',
    );

    final saved = await _findProgress(userId: userId, articleId: articleId);
    if (saved != null) {
      await _enqueueProgressSync(saved, baseVersion: baseVersion, nowMs: nowMs);
    }

    final vocabCountRow = await db
        .customSelect(
          '''
          SELECT COUNT(*) AS cnt
          FROM vocabulary
          WHERE user_id = ? AND article_id = ? AND deleted_at IS NULL
          ''',
          variables: <Variable<Object>>[
            Variable.withString(userId),
            Variable.withString(articleId),
          ],
        )
        .getSingle();
    final articleVocabCount = vocabCountRow.read<int>('cnt');

    final completedRows = await db
        .customSelect(
          '''
          SELECT completed_at
          FROM reading_progress
          WHERE user_id = ? AND completed_at IS NOT NULL
          ''',
          variables: <Variable<Object>>[Variable.withString(userId)],
        )
        .get();
    final completedTimestamps = completedRows
        .map((QueryRow r) => r.read<int>('completed_at'))
        .toList(growable: false);
    final streakDays = calculateStreakDays(completedTimestamps, now: now);

    return CompletionSummary(
      sessionReadSeconds: sessionReadSeconds,
      totalReadSeconds: effectiveSeconds,
      articleVocabCount: articleVocabCount,
      streakDays: streakDays,
      isFirstCompletion: isFirstCompletion,
      nextArticleId: nextArticleId,
    );
  }

  Future<void> _enqueueProgressSync(
    ReadingProgressRecord record, {
    required int baseVersion,
    required int nowMs,
  }) {
    final payload = RemoteReadingProgressPayload(
      userId: record.userId,
      articleId: record.articleId,
      progressRatio: record.progressRatio,
      scrollOffset: record.scrollOffset,
      anchorParagraphIdx: record.anchorParagraphIdx,
      isCompleted: record.isCompleted,
      completedAt: record.completedAt,
      totalReadSeconds: record.totalReadSeconds,
      lastReadAt: record.lastReadAt,
      version: record.version,
    );
    return db.enqueueSyncOutbox(
      id: _uuid.v4(),
      userId: record.userId,
      entityType: 'reading_progress',
      entityKey: record.articleId,
      operation: 'upsert',
      payloadJson: jsonEncode(payload.toJson()),
      baseVersion: baseVersion,
      nowMs: nowMs,
    );
  }

  Future<ReadingProgressRecord?> _findProgress({
    required String userId,
    required String articleId,
  }) {
    return (db.select(db.readingProgress)..where(
          (tbl) => tbl.userId.equals(userId) & tbl.articleId.equals(articleId),
        ))
        .getSingleOrNull();
  }

  Future<(String?, String?)> _resolveNeighbors({
    required String articleId,
    List<String>? orderedArticleIds,
  }) async {
    List<String> ids;
    if (orderedArticleIds != null && orderedArticleIds.contains(articleId)) {
      ids = orderedArticleIds;
    } else {
      final rows = await db
          .customSelect('SELECT id FROM articles ORDER BY published_at DESC')
          .get();
      ids = rows.map((QueryRow r) => r.read<String>('id')).toList();
    }

    final idx = ids.indexOf(articleId);
    if (idx < 0) {
      return (null, null);
    }
    final prevId = idx > 0 ? ids[idx - 1] : null;
    final nextId = idx + 1 < ids.length ? ids[idx + 1] : null;
    return (prevId, nextId);
  }
}

final Provider<ReaderRepository> readerRepositoryProvider =
    Provider<ReaderRepository>((Ref ref) {
      return ReaderRepository(
        db: ref.watch(appDatabaseProvider),
        remote: ref.watch(remoteDataSourceProvider),
      );
    });
