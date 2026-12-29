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

/// 远端数据源抽象接口（业务层仅依赖该抽象，便于替换真实后端）。
abstract class RemoteDataSource {
  Future<List<RemoteArticleMeta>> fetchArticleCatalog({required String token});

  Future<RemoteArticleDetail> fetchArticleDetail({
    required String token,
    required String articleId,
  });

  /// 模拟后台更新某篇文章版本与正文，用于验证版本号缓存失效拉新机制。
  void bumpArticleRemoteVersion(String articleId, {String? appendedNote});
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
  void bumpArticleRemoteVersion(String articleId, {String? appendedNote}) {
    final nextDelta = (_versionDelta[articleId] ?? 0) + 1;
    _versionDelta[articleId] = nextDelta;
    final note =
        appendedNote ??
        'Editor\'s revision note (v${1 + nextDelta}): Additional context added for close reading.';
    _appendedNotes.putIfAbsent(articleId, () => <String>[]).add(note);
  }
}
