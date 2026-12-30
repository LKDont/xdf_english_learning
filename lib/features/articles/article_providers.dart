import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_providers.dart';
import '../../core/mock/connectivity_service.dart';
import '../../core/mock/mock_remote_client.dart';
import '../auth/auth_providers.dart';
import 'article_models.dart';
import 'article_repository.dart';

/// 列表首屏/切换筛选骨架屏最短展示时长（测试中可覆盖为 `Duration.zero`）。
final Provider<Duration> articleSkeletonDelayProvider = Provider<Duration>(
  (Ref ref) => const Duration(milliseconds: 480),
);

/// 列表触底分页加载的最短过渡时长（测试中可覆盖为 `Duration.zero`）。
final Provider<Duration> articleLoadMoreDelayProvider = Provider<Duration>(
  (Ref ref) => const Duration(milliseconds: 360),
);

final Provider<ArticleRepository> articleRepositoryProvider =
    Provider<ArticleRepository>((Ref ref) {
      return ArticleRepository(
        db: ref.watch(appDatabaseProvider),
        remote: ref.watch(remoteDataSourceProvider),
      );
    });

/// 文章列表页面状态模型。
class ArticleListState {
  const ArticleListState({
    this.items = const <ArticleWithProgress>[],
    this.category = ArticleCategoryOption.all,
    this.difficulty = ArticleDifficultyOption.all,
    this.currentPage = 0,
    this.totalCount = 0,
    this.hasMore = true,
    this.isInitialLoading = true,
    this.isLoadingMore = false,
    this.isRefreshing = false,
  });

  final List<ArticleWithProgress> items;
  final String category;
  final String difficulty;
  final int currentPage;
  final int totalCount;
  final bool hasMore;
  final bool isInitialLoading;
  final bool isLoadingMore;
  final bool isRefreshing;

  int get totalPages {
    final effectiveTotal = totalCount > items.length
        ? totalCount
        : items.length;
    if (effectiveTotal <= 0) {
      return 1;
    }
    return (effectiveTotal + ArticleListController.pageSize - 1) ~/
        ArticleListController.pageSize;
  }

  int get currentPageNumber => (currentPage + 1).clamp(1, totalPages);

  int get nextPageNumber => (currentPage + 2).clamp(1, totalPages);

  ArticleListState copyWith({
    List<ArticleWithProgress>? items,
    String? category,
    String? difficulty,
    int? currentPage,
    int? totalCount,
    bool? hasMore,
    bool? isInitialLoading,
    bool? isLoadingMore,
    bool? isRefreshing,
  }) {
    return ArticleListState(
      items: items ?? this.items,
      category: category ?? this.category,
      difficulty: difficulty ?? this.difficulty,
      currentPage: currentPage ?? this.currentPage,
      totalCount: totalCount ?? this.totalCount,
      hasMore: hasMore ?? this.hasMore,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isRefreshing: isRefreshing ?? this.isRefreshing,
    );
  }
}

/// 文章列表控制器：负责分类/难度筛选、每页 6 条分页、骨架屏过渡与下拉刷新。
class ArticleListController extends Notifier<ArticleListState> {
  static const int pageSize = 6;

  bool _disposed = false;
  int _loadToken = 0;

  @override
  ArticleListState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    // 监听当前登录用户变化，切换账号时自动重新加载对应用户的阅读进度。
    ref.watch(authControllerProvider.select((s) => s.session?.user.id));
    unawaited(Future<void>.microtask(() => _loadFirstPage(showSkeleton: true)));
    return const ArticleListState();
  }

  String get _currentUserId =>
      ref.read(authControllerProvider).session?.user.id ?? '';

  String? get _currentToken => ref.read(authControllerProvider).session?.token;

  Future<void> selectCategory(String category) async {
    if (category == state.category) {
      return;
    }
    state = state.copyWith(category: category, currentPage: 0);
    await _loadFirstPage(showSkeleton: true);
  }

  Future<void> selectDifficulty(String difficulty) async {
    if (difficulty == state.difficulty) {
      return;
    }
    state = state.copyWith(difficulty: difficulty, currentPage: 0);
    await _loadFirstPage(showSkeleton: true);
  }

  Future<void> _loadFirstPage({
    required bool showSkeleton,
    bool localOnly = false,
  }) async {
    final token = ++_loadToken;
    Future<void>? minDelayFuture;
    if (showSkeleton) {
      state = state.copyWith(
        isInitialLoading: true,
        isLoadingMore: false,
        currentPage: 0,
      );
      final delay = ref.read(articleSkeletonDelayProvider);
      if (delay > Duration.zero) {
        minDelayFuture = Future<void>.delayed(delay);
      }
    }

    final ArticlePageResult result;
    try {
      result = await ref
          .read(articleRepositoryProvider)
          .fetchPage(
            userId: _currentUserId,
            token: _currentToken,
            isOffline: ref.read(connectivityProvider),
            localOnly: localOnly,
            category: state.category,
            difficulty: state.difficulty,
            page: 0,
            pageSize: pageSize,
          );
    } on UnauthorizedException {
      if (!_disposed && token == _loadToken) {
        state = state.copyWith(isInitialLoading: false, isRefreshing: false);
      }
      return;
    }

    if (minDelayFuture != null) {
      await minDelayFuture;
    }
    if (_disposed || token != _loadToken) {
      return;
    }

    state = state.copyWith(
      items: result.items,
      currentPage: 0,
      totalCount: result.totalCount,
      hasMore: result.hasMore,
      isInitialLoading: false,
      isLoadingMore: false,
      isRefreshing: false,
    );
  }

  /// 滚动触底加载下一页（每次追加 6 条，附带可配置的最短骨架过渡时长以呈现清晰分页反馈）。
  Future<void> loadMore() async {
    if (state.isInitialLoading || state.isLoadingMore || !state.hasMore) {
      return;
    }
    final token = _loadToken;
    final nextPage = state.currentPage + 1;
    state = state.copyWith(isLoadingMore: true);

    final delay = ref.read(articleLoadMoreDelayProvider);
    final minDelayFuture = delay > Duration.zero
        ? Future<void>.delayed(delay)
        : null;

    final ArticlePageResult result;
    try {
      result = await ref
          .read(articleRepositoryProvider)
          .fetchPage(
            userId: _currentUserId,
            token: _currentToken,
            isOffline: ref.read(connectivityProvider),
            category: state.category,
            difficulty: state.difficulty,
            page: nextPage,
            pageSize: pageSize,
          );
    } on UnauthorizedException {
      if (!_disposed && token == _loadToken) {
        state = state.copyWith(isLoadingMore: false);
      }
      return;
    }

    if (minDelayFuture != null) {
      await minDelayFuture;
    }
    if (_disposed || token != _loadToken) {
      return;
    }

    state = state.copyWith(
      items: <ArticleWithProgress>[...state.items, ...result.items],
      currentPage: nextPage,
      totalCount: result.totalCount,
      hasMore: result.hasMore,
      isLoadingMore: false,
    );
  }

  /// 静默从本地 SQLite 重新同步当前已加载页数的数据（从阅读页返回时平滑刷新进度环与缓存状态）。
  Future<void> reloadFromLocal() async {
    if (_disposed || state.isInitialLoading) {
      return;
    }
    final token = _loadToken;
    final loadedPageCount = state.currentPage + 1;
    final aggregated = <ArticleWithProgress>[];
    var hasMore = false;
    var totalCount = state.totalCount;

    for (var page = 0; page < loadedPageCount; page++) {
      final result = await ref
          .read(articleRepositoryProvider)
          .fetchPage(
            userId: _currentUserId,
            localOnly: true,
            category: state.category,
            difficulty: state.difficulty,
            page: page,
            pageSize: pageSize,
          );
      if (_disposed || token != _loadToken) {
        return;
      }
      aggregated.addAll(result.items);
      hasMore = result.hasMore;
      totalCount = result.totalCount;
      if (!hasMore) {
        break;
      }
    }

    state = state.copyWith(
      items: aggregated,
      totalCount: totalCount,
      hasMore: hasMore,
    );
  }

  /// 下拉刷新：在线同步最新远端元信息，离线优雅降级展示本地缓存并返回提示文案。
  Future<String> refresh() async {
    state = state.copyWith(isRefreshing: true);
    final isOffline = ref.read(connectivityProvider);
    final authToken = ref.read(authControllerProvider).session?.token;

    String feedback;
    if (isOffline || authToken == null || authToken.isEmpty) {
      feedback = '当前处于离线模式，已展示本地缓存列表';
    } else {
      try {
        await ref
            .read(articleRepositoryProvider)
            .refreshCatalogFromRemote(token: authToken);
        feedback = '已更新最新文章列表';
      } on OfflineNetworkException {
        feedback = '当前处于离线模式，已展示本地缓存列表';
      } on UnauthorizedException {
        feedback = '登录状态已失效，请重新登录';
      } on Object {
        feedback = '刷新失败，已展示本地缓存列表';
      }
    }

    if (!_disposed) {
      await _loadFirstPage(showSkeleton: false, localOnly: true);
    }
    return feedback;
  }
}

final NotifierProvider<ArticleListController, ArticleListState>
articleListControllerProvider =
    NotifierProvider<ArticleListController, ArticleListState>(
      ArticleListController.new,
    );

/// 最近 10 条搜索历史控制器（SharedPreferences 持久化）。
class SearchHistoryController extends Notifier<List<String>> {
  bool _disposed = false;

  @override
  List<String> build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    unawaited(Future<void>.microtask(_load));
    return const <String>[];
  }

  Future<void> _load() async {
    final loaded = await ref
        .read(articleRepositoryProvider)
        .loadSearchHistory();
    if (!_disposed) {
      state = loaded;
    }
  }

  Future<void> add(String keyword) async {
    final updated = await ref
        .read(articleRepositoryProvider)
        .addSearchHistory(keyword);
    if (!_disposed) {
      state = updated;
    }
  }

  Future<void> remove(String keyword) async {
    final updated = await ref
        .read(articleRepositoryProvider)
        .removeSearchHistory(keyword);
    if (!_disposed) {
      state = updated;
    }
  }

  Future<void> clear() async {
    await ref.read(articleRepositoryProvider).clearSearchHistory();
    if (!_disposed) {
      state = const <String>[];
    }
  }
}

final NotifierProvider<SearchHistoryController, List<String>>
searchHistoryProvider = NotifierProvider<SearchHistoryController, List<String>>(
  SearchHistoryController.new,
);
