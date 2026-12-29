import 'package:flutter/services.dart';

import '../db/seed_loader.dart';
import 'mock_token_service.dart';

/// 远端鉴权失败异常（对应 HTTP 401）。
class UnauthorizedException implements Exception {
  const UnauthorizedException([this.message = '登录状态已失效，请重新登录']);

  final int statusCode = 401;
  final String message;

  @override
  String toString() => 'UnauthorizedException($statusCode): $message';
}

/// 离线 / 模拟断网异常。
class OfflineNetworkException implements Exception {
  const OfflineNetworkException([this.message = '当前处于离线模式，无法连接服务器']);

  final String message;

  @override
  String toString() => 'OfflineNetworkException: $message';
}

/// 远端资源不存在异常（对应 HTTP 404）。
class RemoteNotFoundException implements Exception {
  const RemoteNotFoundException(this.message);

  final String message;

  @override
  String toString() => 'RemoteNotFoundException: $message';
}

/// 远端文章目录元信息。
class RemoteArticleMeta {
  const RemoteArticleMeta({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.summary,
    required this.coverAsset,
    required this.category,
    required this.difficulty,
    required this.wordCount,
    required this.estimatedMinutes,
    required this.publishedAt,
    required this.remoteVersion,
  });

  final String id;
  final String title;
  final String subtitle;
  final String summary;
  final String coverAsset;
  final String category;
  final String difficulty;
  final int wordCount;
  final int estimatedMinutes;
  final int publishedAt;
  final int remoteVersion;
}

/// 远端文章完整正文响应。
class RemoteArticleDetail {
  const RemoteArticleDetail({
    required this.articleId,
    required this.content,
    required this.remoteVersion,
    required this.updatedAt,
  });

  final String articleId;
  final String content;
  final int remoteVersion;
  final int updatedAt;
}

/// 远端阅读进度同步载荷。
class RemoteReadingProgressPayload {
  const RemoteReadingProgressPayload({
    required this.userId,
    required this.articleId,
    required this.progressRatio,
    required this.scrollOffset,
    required this.anchorParagraphIdx,
    required this.isCompleted,
    required this.completedAt,
    required this.totalReadSeconds,
    required this.lastReadAt,
    required this.version,
  });

  factory RemoteReadingProgressPayload.fromJson(Map<String, dynamic> json) {
    return RemoteReadingProgressPayload(
      userId: json['user_id'] as String,
      articleId: json['article_id'] as String,
      progressRatio: (json['progress_ratio'] as num).toDouble(),
      scrollOffset: (json['scroll_offset'] as num).toDouble(),
      anchorParagraphIdx: json['anchor_paragraph_idx'] as int? ?? 0,
      isCompleted: json['is_completed'] as int? ?? 0,
      completedAt: json['completed_at'] as int?,
      totalReadSeconds: json['total_read_seconds'] as int? ?? 0,
      lastReadAt: json['last_read_at'] as int,
      version: json['version'] as int? ?? 1,
    );
  }

  final String userId;
  final String articleId;
  final double progressRatio;
  final double scrollOffset;
  final int anchorParagraphIdx;
  final int isCompleted;
  final int? completedAt;
  final int totalReadSeconds;
  final int lastReadAt;
  final int version;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'user_id': userId,
      'article_id': articleId,
      'progress_ratio': progressRatio,
      'scroll_offset': scrollOffset,
      'anchor_paragraph_idx': anchorParagraphIdx,
      'is_completed': isCompleted,
      'completed_at': completedAt,
      'total_read_seconds': totalReadSeconds,
      'last_read_at': lastReadAt,
      'version': version,
    };
  }
}

/// 远端生词本同步载荷（保留软删除墓碑时间戳 `deletedAt`）。
class RemoteVocabularyPayload {
  const RemoteVocabularyPayload({
    required this.id,
    required this.userId,
    required this.word,
    required this.normalizedWord,
    required this.phonetic,
    required this.meaning,
    required this.articleId,
    required this.paragraphIdx,
    required this.sentenceContext,
    required this.createdAt,
    required this.updatedAt,
    required this.deletedAt,
    required this.version,
  });

  factory RemoteVocabularyPayload.fromJson(Map<String, dynamic> json) {
    return RemoteVocabularyPayload(
      id: json['id'] as String,
      userId: json['user_id'] as String,
      word: json['word'] as String,
      normalizedWord: json['normalized_word'] as String,
      phonetic: json['phonetic'] as String? ?? '',
      meaning: json['meaning'] as String,
      articleId: json['article_id'] as String,
      paragraphIdx: json['paragraph_idx'] as int? ?? 0,
      sentenceContext: json['sentence_context'] as String? ?? '',
      createdAt: json['created_at'] as int,
      updatedAt: json['updated_at'] as int,
      deletedAt: json['deleted_at'] as int?,
      version: json['version'] as int? ?? 1,
    );
  }

  final String id;
  final String userId;
  final String word;
  final String normalizedWord;
  final String phonetic;
  final String meaning;
  final String articleId;
  final int paragraphIdx;
  final String sentenceContext;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;
  final int version;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'user_id': userId,
      'word': word,
      'normalized_word': normalizedWord,
      'phonetic': phonetic,
      'meaning': meaning,
      'article_id': articleId,
      'paragraph_idx': paragraphIdx,
      'sentence_context': sentenceContext,
      'created_at': createdAt,
      'updated_at': updatedAt,
      'deleted_at': deletedAt,
      'version': version,
    };
  }
}

/// 远端单实体同步响应（若存在版本冲突则返回远端快照供引擎合并）。
class RemoteSyncResult<T> {
  const RemoteSyncResult({
    required this.hadConflict,
    required this.serverState,
  });

  final bool hadConflict;
  final T serverState;
}

/// 远端数据源抽象接口（业务层仅依赖该抽象，便于替换真实后端）。
abstract class RemoteDataSource {
  Future<List<RemoteArticleMeta>> fetchArticleCatalog({required String token});

  Future<RemoteArticleDetail> fetchArticleDetail({
    required String token,
    required String articleId,
  });

  /// 同步单条阅读进度至远端；若远端版本高于 `baseVersion` 则返回冲突与远端快照。
  Future<RemoteSyncResult<RemoteReadingProgressPayload>> syncReadingProgress({
    required String token,
    required RemoteReadingProgressPayload payload,
    required int baseVersion,
  });

  /// 同步单条生词记录至远端；若远端版本高于 `baseVersion` 则返回冲突与远端快照。
  Future<RemoteSyncResult<RemoteVocabularyPayload>> syncVocabulary({
    required String token,
    required RemoteVocabularyPayload payload,
    required int baseVersion,
  });

  /// 模拟后台更新某篇文章版本与正文，用于验证版本号缓存失效拉新机制，返回新版本号。
  int bumpArticleRemoteVersion(String articleId, {String? appendedNote});
}

/// 零后端本地 Mock 远端数据源实现。
class MockRemoteDataSource implements RemoteDataSource {
  MockRemoteDataSource({
    required this.tokenService,
    required this.isOffline,
    this.latency = const Duration(milliseconds: 180),
    this.bundle,
    this.onUnauthorized,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final MockTokenService tokenService;
  final bool Function() isOffline;
  final Duration latency;
  final AssetBundle? bundle;
  final void Function()? onUnauthorized;
  final DateTime Function() _clock;

  final Map<String, int> _versionDelta = <String, int>{};
  final Map<String, List<String>> _appendedNotes = <String, List<String>>{};
  final Map<String, RemoteReadingProgressPayload> _remoteProgress =
      <String, RemoteReadingProgressPayload>{};
  final Map<String, RemoteVocabularyPayload> _remoteVocabulary =
      <String, RemoteVocabularyPayload>{};

  static String _progressKey(String userId, String articleId) =>
      '$userId::$articleId';

  static String _vocabKey(String userId, String normalizedWord) =>
      '$userId::${normalizedWord.trim().toLowerCase()}';

  /// 供测试或调试注入模拟云端阅读进度快照，用于触发版本冲突合并。
  void seedRemoteReadingProgress(RemoteReadingProgressPayload snapshot) {
    _remoteProgress[_progressKey(snapshot.userId, snapshot.articleId)] =
        snapshot;
  }

  /// 供测试或调试注入模拟云端生词本快照，用于触发 LWW 与墓碑冲突合并。
  void seedRemoteVocabulary(RemoteVocabularyPayload snapshot) {
    _remoteVocabulary[_vocabKey(snapshot.userId, snapshot.normalizedWord)] =
        snapshot;
  }

  /// 读取模拟云端最新阅读进度快照（便于单测断言两端收敛）。
  RemoteReadingProgressPayload? peekRemoteReadingProgress(
    String userId,
    String articleId,
  ) {
    return _remoteProgress[_progressKey(userId, articleId)];
  }

  /// 读取模拟云端最新生词快照（便于单测断言两端收敛）。
  RemoteVocabularyPayload? peekRemoteVocabulary(
    String userId,
    String normalizedWord,
  ) {
    return _remoteVocabulary[_vocabKey(userId, normalizedWord)];
  }

  void _ensureOnline() {
    if (isOffline()) {
      throw const OfflineNetworkException();
    }
  }

  MockTokenClaims _authorize(String token) {
    final bearerHeader = token.trim().startsWith('Bearer ')
        ? token.trim()
        : MockTokenService.formatBearerHeader(token);
    final result = tokenService.verifyToken(bearerHeader, now: _clock());
    if (!result.isValid) {
      onUnauthorized?.call();
      throw UnauthorizedException(
        result.status == MockTokenStatus.expired
            ? '登录凭证已过期，请重新登录'
            : '身份验证失败，请重新登录',
      );
    }
    return result.claims!;
  }

  Future<void> _simulateLatency() async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
  }

  @override
  Future<List<RemoteArticleMeta>> fetchArticleCatalog({
    required String token,
  }) async {
    _ensureOnline();
    _authorize(token);
    await _simulateLatency();

    final rawList = await SeedLoader.loadSeedArticlesJson(bundle: bundle);
    return rawList
        .map((Map<String, dynamic> item) {
          final id = item['id'] as String;
          final baseVersion = item['remote_version'] as int? ?? 1;
          final extraVersion = _versionDelta[id] ?? 0;
          return RemoteArticleMeta(
            id: id,
            title: item['title'] as String,
            subtitle: item['subtitle'] as String,
            summary: item['summary'] as String,
            coverAsset: item['cover_asset'] as String,
            category: item['category'] as String,
            difficulty: item['difficulty'] as String,
            wordCount: item['word_count'] as int,
            estimatedMinutes: item['estimated_minutes'] as int,
            publishedAt: item['published_at'] as int,
            remoteVersion: baseVersion + extraVersion,
          );
        })
        .toList(growable: false);
  }

  @override
  Future<RemoteArticleDetail> fetchArticleDetail({
    required String token,
    required String articleId,
  }) async {
    _ensureOnline();
    _authorize(token);
    await _simulateLatency();

    final rawList = await SeedLoader.loadSeedArticlesJson(bundle: bundle);
    Map<String, dynamic>? matched;
    for (final item in rawList) {
      if (item['id'] == articleId) {
        matched = item;
        break;
      }
    }
    if (matched == null) {
      throw RemoteNotFoundException('未找到文章：$articleId');
    }

    final baseVersion = matched['remote_version'] as int? ?? 1;
    final extraVersion = _versionDelta[articleId] ?? 0;
    final baseContent = matched['content'] as String? ?? '';
    final notes = _appendedNotes[articleId];
    final content = (notes == null || notes.isEmpty)
        ? baseContent
        : '$baseContent\n\n${notes.join('\n\n')}';

    return RemoteArticleDetail(
      articleId: articleId,
      content: content,
      remoteVersion: baseVersion + extraVersion,
      updatedAt: _clock().millisecondsSinceEpoch,
    );
  }

  @override
  Future<RemoteSyncResult<RemoteReadingProgressPayload>> syncReadingProgress({
    required String token,
    required RemoteReadingProgressPayload payload,
    required int baseVersion,
  }) async {
    _ensureOnline();
    _authorize(token);
    await _simulateLatency();

    final key = _progressKey(payload.userId, payload.articleId);
    final existing = _remoteProgress[key];
    if (existing != null && existing.version > baseVersion) {
      return RemoteSyncResult<RemoteReadingProgressPayload>(
        hadConflict: true,
        serverState: existing,
      );
    }

    _remoteProgress[key] = payload;
    return RemoteSyncResult<RemoteReadingProgressPayload>(
      hadConflict: false,
      serverState: payload,
    );
  }

  @override
  Future<RemoteSyncResult<RemoteVocabularyPayload>> syncVocabulary({
    required String token,
    required RemoteVocabularyPayload payload,
    required int baseVersion,
  }) async {
    _ensureOnline();
    _authorize(token);
    await _simulateLatency();

    final key = _vocabKey(payload.userId, payload.normalizedWord);
    final existing = _remoteVocabulary[key];
    if (existing != null && existing.version > baseVersion) {
      return RemoteSyncResult<RemoteVocabularyPayload>(
        hadConflict: true,
        serverState: existing,
      );
    }

    _remoteVocabulary[key] = payload;
    return RemoteSyncResult<RemoteVocabularyPayload>(
      hadConflict: false,
      serverState: payload,
    );
  }

  @override
  int bumpArticleRemoteVersion(String articleId, {String? appendedNote}) {
    final nextDelta = (_versionDelta[articleId] ?? 0) + 1;
    _versionDelta[articleId] = nextDelta;
    final nextVersion = 1 + nextDelta;
    final note =
        appendedNote ??
        'Editor\'s revision note (v$nextVersion): Additional context added for close reading.';
    _appendedNotes.putIfAbsent(articleId, () => <String>[]).add(note);
    return nextVersion;
  }
}
