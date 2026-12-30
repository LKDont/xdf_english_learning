import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/db/app_database.dart';
import '../../core/mock/mock_remote_client.dart';
import 'article_models.dart';

/// 文章分页、刷新、全文搜索与搜索历史仓库：
/// - 在线优先通过 [RemoteDataSource] 拉取远端分页与搜索结果并幂等写回本地 SQLite 缓存（保留正文与进度）；
/// - 离线或网络异常时无缝降级查询本地 SQLite，保证 Offline-First 体验且可一键切换真实后端。
class ArticleRepository {
  ArticleRepository({
    required this.db,
    required this.remote,
    Future<SharedPreferences> Function()? prefsFactory,
  }) : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance;

  static const String searchHistoryPrefKey = 'readflow_search_history_v1';
  static const int maxSearchHistory = 10;

  final AppDatabase db;
  final RemoteDataSource remote;
  final Future<SharedPreferences> Function() _prefsFactory;

  /// 将远端返回的文章元信息批量幂等写入 SQLite（仅更新元信息与 `remote_version`，完整保留本地已缓存正文）。
  Future<void> _upsertRemoteArticleMetas(List<RemoteArticleMeta> metas) async {
    if (metas.isEmpty) {
      return;
    }
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    await db.transaction(() async {
      for (final meta in metas) {
        final updated =
            await (db.update(
              db.articles,
            )..where((tbl) => tbl.id.equals(meta.id))).write(
              ArticlesCompanion(
                title: Value<String>(meta.title),
                subtitle: Value<String>(meta.subtitle),
                summary: Value<String>(meta.summary),
                coverAsset: Value<String>(meta.coverAsset),
                category: Value<String>(meta.category),
                difficulty: Value<String>(meta.difficulty),
                wordCount: Value<int>(meta.wordCount),
                estimatedMinutes: Value<int>(meta.estimatedMinutes),
                publishedAt: Value<int>(meta.publishedAt),
                remoteVersion: Value<int>(meta.remoteVersion),
                updatedAt: Value<int>(nowMs),
              ),
            );
        if (updated == 0) {
          await db
              .into(db.articles)
              .insert(
                ArticlesCompanion.insert(
                  id: meta.id,
                  title: meta.title,
                  subtitle: meta.subtitle,
                  summary: meta.summary,
                  coverAsset: meta.coverAsset,
                  category: meta.category,
                  difficulty: meta.difficulty,
                  wordCount: meta.wordCount,
                  estimatedMinutes: meta.estimatedMinutes,
                  publishedAt: meta.publishedAt,
                  remoteVersion: Value<int>(meta.remoteVersion),
                  updatedAt: nowMs,
                ),
                mode: InsertMode.insertOrIgnore,
              );
        }
      }
    });
  }

  /// 按指定文章 ID 顺序从 SQLite 加载缓存状态并左连接当前用户阅读进度。
  Future<List<ArticleWithProgress>> _loadArticlesWithProgressByIds({
    required String userId,
    required List<String> articleIds,
  }) async {
    if (articleIds.isEmpty) {
      return const <ArticleWithProgress>[];
    }
    final placeholders = List<String>.filled(articleIds.length, '?').join(', ');
    final variables = <Variable<Object>>[
      Variable.withString(userId),
      ...articleIds.map(Variable.withString),
    ];

    final rows = await db
        .customSelect(
          '''
          SELECT
            a.id AS a_id,
            a.title AS a_title,
            a.subtitle AS a_subtitle,
            a.summary AS a_summary,
            a.content AS a_content,
            a.cover_asset AS a_cover_asset,
            a.category AS a_category,
            a.difficulty AS a_difficulty,
            a.word_count AS a_word_count,
            a.estimated_minutes AS a_estimated_minutes,
            a.published_at AS a_published_at,
            a.remote_version AS a_remote_version,
            a.cached_version AS a_cached_version,
            a.is_cached AS a_is_cached,
            a.cached_at AS a_cached_at,
            a.updated_at AS a_updated_at,
            p.user_id AS p_user_id,
            p.article_id AS p_article_id,
            p.progress_ratio AS p_progress_ratio,
            p.scroll_offset AS p_scroll_offset,
            p.anchor_paragraph_idx AS p_anchor_paragraph_idx,
            p.is_completed AS p_is_completed,
            p.completed_at AS p_completed_at,
            p.total_read_seconds AS p_total_read_seconds,
            p.last_read_at AS p_last_read_at,
            p.version AS p_version,
            p.sync_status AS p_sync_status
          FROM articles a
          LEFT JOIN reading_progress p
            ON a.id = p.article_id AND p.user_id = ?
          WHERE a.id IN ($placeholders)
          ''',
          variables: variables,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.articles,
            db.readingProgress,
          },
        )
        .get();

    final byId = <String, ArticleWithProgress>{
      for (final row in rows) row.read<String>('a_id'): _mapRow(row),
    };
    return articleIds
        .map((String id) => byId[id])
        .whereType<ArticleWithProgress>()
        .toList(growable: false);
  }

  /// 按分类与难度分页获取文章列表：
  /// 在线且持有有效 Token 时调用 [RemoteDataSource.fetchArticlePage] 并写回本地缓存；
  /// 离线、`localOnly` 或远端断网异常时自动降级查询本地 SQLite。
  Future<ArticlePageResult> fetchPage({
    required String userId,
    String? token,
    bool isOffline = false,
    bool localOnly = false,
    String category = ArticleCategoryOption.all,
    String difficulty = ArticleDifficultyOption.all,
    required int page,
    int pageSize = 6,
  }) async {
    if (!localOnly && !isOffline && token != null && token.trim().isNotEmpty) {
      try {
        final remotePage = await remote.fetchArticlePage(
          token: token,
          category: category,
          difficulty: difficulty,
          page: page,
          pageSize: pageSize,
        );
        await _upsertRemoteArticleMetas(remotePage.items);
        final items = await _loadArticlesWithProgressByIds(
          userId: userId,
          articleIds: remotePage.items
              .map((RemoteArticleMeta m) => m.id)
              .toList(growable: false),
        );
        return ArticlePageResult(
          items: items,
          hasMore: remotePage.hasMore,
          totalCount: remotePage.totalCount,
        );
      } on OfflineNetworkException {
        // 断网时无缝降级至本地 SQLite 缓存分页
      }
    }

    return _fetchPageFromLocal(
      userId: userId,
      category: category,
      difficulty: difficulty,
      page: page,
      pageSize: pageSize,
    );
  }

  /// 纯本地 SQLite 分页查询（左连接当前用户阅读进度，并返回筛选总数）。
  Future<ArticlePageResult> _fetchPageFromLocal({
    required String userId,
    String category = ArticleCategoryOption.all,
    String difficulty = ArticleDifficultyOption.all,
    required int page,
    int pageSize = 6,
  }) async {
    final whereClauses = <String>[];
    final filterVariables = <Variable<Object>>[];

    if (category != ArticleCategoryOption.all) {
      whereClauses.add('a.category = ?');
      filterVariables.add(Variable.withString(category));
    }
    if (difficulty != ArticleCategoryOption.all) {
      whereClauses.add('a.difficulty = ?');
      filterVariables.add(Variable.withString(difficulty));
    }

    final whereSql = whereClauses.isEmpty
        ? ''
        : 'WHERE ${whereClauses.join(' AND ')}';
    final offset = page * pageSize;

    final variables = <Variable<Object>>[
      Variable.withString(userId),
      ...filterVariables,
      Variable.withInt(pageSize + 1),
      Variable.withInt(offset),
    ];

    final countRow = await db
        .customSelect(
          '''
          SELECT COUNT(*) AS total_count
          FROM articles a
          $whereSql
          ''',
          variables: filterVariables,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{db.articles},
        )
        .getSingle();
    final totalCount = countRow.read<int>('total_count');

    final rows = await db
        .customSelect(
          '''
          SELECT
            a.id AS a_id,
            a.title AS a_title,
            a.subtitle AS a_subtitle,
            a.summary AS a_summary,
            a.content AS a_content,
            a.cover_asset AS a_cover_asset,
            a.category AS a_category,
            a.difficulty AS a_difficulty,
            a.word_count AS a_word_count,
            a.estimated_minutes AS a_estimated_minutes,
            a.published_at AS a_published_at,
            a.remote_version AS a_remote_version,
            a.cached_version AS a_cached_version,
            a.is_cached AS a_is_cached,
            a.cached_at AS a_cached_at,
            a.updated_at AS a_updated_at,
            p.user_id AS p_user_id,
            p.article_id AS p_article_id,
            p.progress_ratio AS p_progress_ratio,
            p.scroll_offset AS p_scroll_offset,
            p.anchor_paragraph_idx AS p_anchor_paragraph_idx,
            p.is_completed AS p_is_completed,
            p.completed_at AS p_completed_at,
            p.total_read_seconds AS p_total_read_seconds,
            p.last_read_at AS p_last_read_at,
            p.version AS p_version,
            p.sync_status AS p_sync_status
          FROM articles a
          LEFT JOIN reading_progress p
            ON a.id = p.article_id AND p.user_id = ?
          $whereSql
          ORDER BY a.published_at DESC
          LIMIT ? OFFSET ?
          ''',
          variables: variables,
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.articles,
            db.readingProgress,
          },
        )
        .get();

    final hasMore = rows.length > pageSize;
    final visibleRows = hasMore ? rows.sublist(0, pageSize) : rows;
    final items = visibleRows.map(_mapRow).toList(growable: false);
    return ArticlePageResult(
      items: items,
      hasMore: hasMore,
      totalCount: totalCount,
    );
  }

  /// 在线下拉刷新：同步远端最新元信息与 `remote_version`，保留本地已缓存正文。
  Future<int> refreshCatalogFromRemote({required String token}) async {
    final metas = await remote.fetchArticleCatalog(token: token);
    await _upsertRemoteArticleMetas(metas);
    return metas.length;
  }

  /// 全文模糊搜索：在线优先通过 [RemoteDataSource.searchArticles] 拉取并缓存远端命中项，
  /// 再融合本地 SQLite 标题/副标题/摘要与已缓存正文检索结果；离线自动纯本地检索。
  Future<List<ArticleSearchResult>> searchArticles({
    required String userId,
    String? token,
    bool isOffline = false,
    required String query,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const <ArticleSearchResult>[];
    }

    var remoteMatchedIds = const <String>{};
    if (!isOffline && token != null && token.trim().isNotEmpty) {
      try {
        final remoteHits = await remote.searchArticles(
          token: token,
          query: trimmed,
        );
        await _upsertRemoteArticleMetas(remoteHits);
        remoteMatchedIds = remoteHits
            .map((RemoteArticleMeta m) => m.id)
            .toSet();
      } on OfflineNetworkException {
        // 离线时自动降级本地 SQLite 全文检索
      }
    }

    final escaped = trimmed
        .toLowerCase()
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final pattern = '%$escaped%';

    final rows = await db
        .customSelect(
          r'''
          SELECT
            a.id AS a_id,
            a.title AS a_title,
            a.subtitle AS a_subtitle,
            a.summary AS a_summary,
            a.content AS a_content,
            a.cover_asset AS a_cover_asset,
            a.category AS a_category,
            a.difficulty AS a_difficulty,
            a.word_count AS a_word_count,
            a.estimated_minutes AS a_estimated_minutes,
            a.published_at AS a_published_at,
            a.remote_version AS a_remote_version,
            a.cached_version AS a_cached_version,
            a.is_cached AS a_is_cached,
            a.cached_at AS a_cached_at,
            a.updated_at AS a_updated_at,
            p.user_id AS p_user_id,
            p.article_id AS p_article_id,
            p.progress_ratio AS p_progress_ratio,
            p.scroll_offset AS p_scroll_offset,
            p.anchor_paragraph_idx AS p_anchor_paragraph_idx,
            p.is_completed AS p_is_completed,
            p.completed_at AS p_completed_at,
            p.total_read_seconds AS p_total_read_seconds,
            p.last_read_at AS p_last_read_at,
            p.version AS p_version,
            p.sync_status AS p_sync_status
          FROM articles a
          LEFT JOIN reading_progress p
            ON a.id = p.article_id AND p.user_id = ?
          WHERE LOWER(a.title) LIKE ? ESCAPE '\'
             OR LOWER(a.subtitle) LIKE ? ESCAPE '\'
             OR LOWER(a.summary) LIKE ? ESCAPE '\'
             OR (a.is_cached = 1 AND LOWER(a.content) LIKE ? ESCAPE '\')
          ORDER BY a.published_at DESC
          ''',
          variables: <Variable<Object>>[
            Variable.withString(userId),
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
            Variable.withString(pattern),
          ],
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.articles,
            db.readingProgress,
          },
        )
        .get();

    final lowerQuery = trimmed.toLowerCase();
    final localItems = rows.map(_mapRow).toList();
    final localIds = localItems.map((ArticleWithProgress e) => e.id).toSet();

    // 若远端正文命中了本地尚未缓存正文的文章，将其并入搜索结果避免漏召回
    final missingRemoteIds = remoteMatchedIds
        .where((String id) => !localIds.contains(id))
        .toList(growable: false);
    if (missingRemoteIds.isNotEmpty) {
      final extraItems = await _loadArticlesWithProgressByIds(
        userId: userId,
        articleIds: missingRemoteIds,
      );
      localItems.addAll(extraItems);
      localItems.sort(
        (ArticleWithProgress a, ArticleWithProgress b) =>
            b.article.publishedAt.compareTo(a.article.publishedAt),
      );
    }

    return localItems
        .map((ArticleWithProgress item) {
          final titleOrSummaryHit =
              item.article.title.toLowerCase().contains(lowerQuery) ||
              item.article.summary.toLowerCase().contains(lowerQuery);
          final contentHit =
              item.isCached &&
              item.article.content.toLowerCase().contains(lowerQuery);

          final snippet = (!titleOrSummaryHit && contentHit)
              ? _extractSnippet(item.article.content, trimmed)
              : item.article.summary;
          return ArticleSearchResult(
            item: item,
            snippet: snippet,
            matchedInContent: contentHit,
          );
        })
        .toList(growable: false);
  }

  Future<SharedPreferences?> _tryGetPrefs() async {
    try {
      return await _prefsFactory();
    } on Object {
      return null;
    }
  }

  /// 读取持久化搜索历史（最多 10 条）。
  Future<List<String>> loadSearchHistory() async {
    final prefs = await _tryGetPrefs();
    final raw = prefs?.getStringList(searchHistoryPrefKey) ?? const <String>[];
    return raw.take(maxSearchHistory).toList(growable: false);
  }

  /// 记录搜索词（去重并置顶，上限 10 条）。
  Future<List<String>> addSearchHistory(String keyword) async {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) {
      return loadSearchHistory();
    }
    final prefs = await _tryGetPrefs();
    final current = List<String>.from(
      prefs?.getStringList(searchHistoryPrefKey) ?? const <String>[],
    );
    current.removeWhere((item) => item.toLowerCase() == trimmed.toLowerCase());
    current.insert(0, trimmed);
    final updated = current.take(maxSearchHistory).toList(growable: false);
    if (prefs != null) {
      await prefs.setStringList(searchHistoryPrefKey, updated);
    }
    return updated;
  }

  /// 删除单条搜索历史。
  Future<List<String>> removeSearchHistory(String keyword) async {
    final prefs = await _tryGetPrefs();
    final current = List<String>.from(
      prefs?.getStringList(searchHistoryPrefKey) ?? const <String>[],
    );
    current.removeWhere((item) => item.toLowerCase() == keyword.toLowerCase());
    if (prefs != null) {
      await prefs.setStringList(searchHistoryPrefKey, current);
    }
    return current;
  }

  /// 一键清空全部搜索历史。
  Future<void> clearSearchHistory() async {
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      await prefs.remove(searchHistoryPrefKey);
    }
  }

  static ArticleWithProgress _mapRow(QueryRow row) {
    final article = ArticleRecord(
      id: row.read<String>('a_id'),
      title: row.read<String>('a_title'),
      subtitle: row.read<String>('a_subtitle'),
      summary: row.read<String>('a_summary'),
      content: row.read<String>('a_content'),
      coverAsset: row.read<String>('a_cover_asset'),
      category: row.read<String>('a_category'),
      difficulty: row.read<String>('a_difficulty'),
      wordCount: row.read<int>('a_word_count'),
      estimatedMinutes: row.read<int>('a_estimated_minutes'),
      publishedAt: row.read<int>('a_published_at'),
      remoteVersion: row.read<int>('a_remote_version'),
      cachedVersion: row.read<int>('a_cached_version'),
      isCached: row.read<int>('a_is_cached'),
      cachedAt: row.readNullable<int>('a_cached_at'),
      updatedAt: row.read<int>('a_updated_at'),
    );

    final progressUserId = row.readNullable<String>('p_user_id');
    final progress = progressUserId == null
        ? null
        : ReadingProgressRecord(
            userId: progressUserId,
            articleId: row.read<String>('p_article_id'),
            progressRatio: row.read<double>('p_progress_ratio'),
            scrollOffset: row.read<double>('p_scroll_offset'),
            anchorParagraphIdx: row.read<int>('p_anchor_paragraph_idx'),
            isCompleted: row.read<int>('p_is_completed'),
            completedAt: row.readNullable<int>('p_completed_at'),
            totalReadSeconds: row.read<int>('p_total_read_seconds'),
            lastReadAt: row.read<int>('p_last_read_at'),
            version: row.read<int>('p_version'),
            syncStatus: row.read<String>('p_sync_status'),
          );

    return ArticleWithProgress(article: article, progress: progress);
  }

  static String _extractSnippet(String content, String query) {
    final flat = content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final idx = flat.toLowerCase().indexOf(query.toLowerCase());
    if (idx < 0) {
      return flat.length <= 120 ? flat : '${flat.substring(0, 120)}...';
    }
    final start = (idx - 36).clamp(0, flat.length);
    final end = (idx + query.length + 72).clamp(0, flat.length);
    final prefix = start > 0 ? '...' : '';
    final suffix = end < flat.length ? '...' : '';
    return '$prefix${flat.substring(start, end)}$suffix';
  }
}
