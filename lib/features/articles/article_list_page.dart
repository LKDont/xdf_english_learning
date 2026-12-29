import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/analytics/impression_tracker.dart';
import '../../core/animations/anim_constants.dart';
import '../../core/animations/shimmer_box.dart';
import '../../core/animations/stagger_item.dart';
import '../../core/mock/connectivity_service.dart';
import 'article_models.dart';
import 'article_providers.dart';
import 'article_search_page.dart';
import 'widgets/article_card.dart';
import 'widgets/sliding_category_tabs.dart';

/// 首页文章列表页（严格对齐 `02_home_and_transitions.jpg` 现代杂志精读风）。
class ArticleListPage extends ConsumerStatefulWidget {
  const ArticleListPage({super.key});

  @override
  ConsumerState<ArticleListPage> createState() => _ArticleListPageState();
}

class _ArticleListPageState extends ConsumerState<ArticleListPage> {
  final ScrollController _scrollController = ScrollController();
  final Set<int> _playedStaggerIndices = <int>{};
  late final ImpressionTracker _impressionTracker;
  int _staggerBatchId = 0;
  String? _lastCategory;
  String? _lastDifficulty;
  bool _wasInitialLoading = true;

  @override
  void initState() {
    super.initState();
    _impressionTracker = ImpressionTracker(
      onExpose: (ImpressionRecord record) {
        if (!mounted) {
          return;
        }
        unawaited(
          ref.read(analyticsServiceProvider).track(
            AnalyticsEventNames.articleListExpose,
            <String, Object?>{
              'article_id': record.articleId,
              'position': record.position,
              'category': record.category,
              'difficulty': record.difficulty,
              'tab': record.tab,
            },
          ),
        );
      },
    );
    _scrollController.addListener(_onScroll);
  }

  @override
  void dispose() {
    _impressionTracker.dispose();
    _scrollController
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 160) {
      unawaited(ref.read(articleListControllerProvider.notifier).loadMore());
    }
  }

  Future<void> _handleRefresh() async {
    final isOffline = ref.read(connectivityProvider);
    final feedback = await ref
        .read(articleListControllerProvider.notifier)
        .refresh();
    if (!mounted) {
      return;
    }
    if (isOffline) {
      unawaited(
        ref.read(analyticsServiceProvider).track(
          AnalyticsEventNames.offlineHit,
          const <String, Object?>{'scene': 'list'},
        ),
      );
    }
    setState(() {
      _staggerBatchId++;
      _playedStaggerIndices.clear();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(feedback),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  void _openSearch() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const ArticleSearchPage(),
      ),
    );
  }

  Future<void> _openArticleReader(ArticleWithProgress item) async {
    final orderedIds = ref
        .read(articleListControllerProvider)
        .items
        .map((ArticleWithProgress e) => e.id)
        .toList(growable: false);
    await AppRouter.pushArticleReader<void>(
      context,
      articleId: item.id,
      initialArticle: item.article,
      orderedArticleIds: orderedIds,
    );
    if (!mounted) {
      return;
    }
    await ref.read(articleListControllerProvider.notifier).reloadFromLocal();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final state = ref.watch(articleListControllerProvider);

    final filterChanged =
        _lastCategory != null &&
        (_lastCategory != state.category ||
            _lastDifficulty != state.difficulty);
    final finishedInitialLoad = _wasInitialLoading && !state.isInitialLoading;
    if (filterChanged || finishedInitialLoad) {
      _staggerBatchId++;
      _playedStaggerIndices.clear();
    }
    _lastCategory = state.category;
    _lastDifficulty = state.difficulty;
    _wasInitialLoading = state.isInitialLoading;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                ReadFlowSpacing.pageHorizontal,
                14,
                8,
                6,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      '发现阅读',
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                            color: colors.inkPrimary,
                          ),
                    ),
                  ),
                  IconButton(
                    key: const Key('open_search_button'),
                    tooltip: '搜索文章',
                    onPressed: _openSearch,
                    icon: Icon(
                      Icons.search_rounded,
                      color: colors.inkPrimary,
                      size: 24,
                    ),
                  ),
                ],
              ),
            ),
            SlidingCategoryTabs(
              selectedCategory: state.category,
              onSelected: (String category) {
                final fromCategory = state.category;
                if (fromCategory != category) {
                  unawaited(
                    ref.read(analyticsServiceProvider).track(
                      AnalyticsEventNames.categorySwitch,
                      <String, Object?>{
                        'from_category': fromCategory,
                        'to_category': category,
                        'difficulty': state.difficulty,
                      },
                    ),
                  );
                }
                unawaited(
                  ref
                      .read(articleListControllerProvider.notifier)
                      .selectCategory(category),
                );
              },
            ),
            SizedBox(
              height: 52,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(
                  horizontal: ReadFlowSpacing.pageHorizontal,
                  vertical: 10,
                ),
                itemCount: ArticleDifficultyOption.codes.length,
                separatorBuilder: (BuildContext context, int index) =>
                    const SizedBox(width: 8),
                itemBuilder: (BuildContext context, int index) {
                  final code = ArticleDifficultyOption.codes[index];
                  final isSelected = state.difficulty == code;
                  return _DifficultyFilterChip(
                    key: Key('difficulty_chip_$code'),
                    label: ArticleDifficultyOption.labelOf(code),
                    selected: isSelected,
                    onTap: () {
                      if (state.difficulty != code) {
                        unawaited(
                          ref.read(analyticsServiceProvider).track(
                            AnalyticsEventNames.categorySwitch,
                            <String, Object?>{
                              'from_category': state.category,
                              'to_category': state.category,
                              'difficulty': code,
                            },
                          ),
                        );
                      }
                      unawaited(
                        ref
                            .read(articleListControllerProvider.notifier)
                            .selectDifficulty(code),
                      );
                    },
                  );
                },
              ),
            ),
            Expanded(child: _buildListBody(context, state)),
          ],
        ),
      ),
    );
  }

  Widget _buildListBody(BuildContext context, ArticleListState state) {
    final colors = context.readFlowColors;

    if (state.isInitialLoading) {
      return const ArticleListShimmerSkeleton(
        key: Key('article_list_shimmer'),
        itemCount: 3,
      );
    }

    if (state.items.isEmpty) {
      return RefreshIndicator(
        color: colors.primary,
        onRefresh: _handleRefresh,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(32),
          children: <Widget>[
            const SizedBox(height: 60),
            Icon(Icons.article_outlined, size: 42, color: colors.inkSecondary),
            const SizedBox(height: 12),
            Text(
              '当前筛选条件下暂无文章',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: colors.inkPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              '切换其他分类或难度继续精读',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.inkSecondary),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: colors.primary,
      onRefresh: _handleRefresh,
      child: ListView.builder(
        key: const Key('article_list_view'),
        controller: _scrollController,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          ReadFlowSpacing.pageHorizontal,
          4,
          ReadFlowSpacing.pageHorizontal,
          24,
        ),
        itemCount: state.items.length + 1,
        itemBuilder: (BuildContext context, int index) {
          if (index == state.items.length) {
            return _buildFooter(context, state);
          }
          final item = state.items[index];
          final sessionId = ref.read(sessionManagerProvider).currentSessionId;
          final filterKey = '${state.category}:${state.difficulty}';
          final shouldAnimate =
              index < AnimConstants.staggerMaxFirstScreenCount &&
              !_playedStaggerIndices.contains(index);
          return Padding(
            padding: const EdgeInsets.only(bottom: ReadFlowSpacing.cardGap),
            child: ImpressionVisibilityDetector(
              tracker: _impressionTracker,
              sessionId: sessionId,
              filterKey: filterKey,
              articleId: item.id,
              position: index,
              category: item.article.category,
              difficulty: item.article.difficulty,
              child: StaggerItem(
                key: ValueKey<String>('stagger_${_staggerBatchId}_${item.id}'),
                index: index,
                batchId: _staggerBatchId,
                shouldAnimate: shouldAnimate,
                onAnimationStarted: () => _playedStaggerIndices.add(index),
                child: ArticleCard(
                  item: item,
                  onTap: () => unawaited(_openArticleReader(item)),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildFooter(BuildContext context, ArticleListState state) {
    final colors = context.readFlowColors;
    if (state.isLoadingMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: colors.primary,
            ),
          ),
        ),
      );
    }
    if (state.hasMore) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Center(
          child: TextButton(
            key: const Key('load_more_articles_button'),
            onPressed: () {
              unawaited(
                ref.read(articleListControllerProvider.notifier).loadMore(),
              );
            },
            style: TextButton.styleFrom(foregroundColor: colors.primary),
            child: const Text('加载更多文章'),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        '已加载全部 ${state.items.length} 篇文章',
        textAlign: TextAlign.center,
        style: ReadFlowTypography.tabularFigures(
          TextStyle(fontSize: 12.5, color: colors.inkSecondary),
        ),
      ),
    );
  }
}

class _DifficultyFilterChip extends StatelessWidget {
  const _DifficultyFilterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Material(
      color: selected ? colors.primary : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.chipBorderRadius,
        side: BorderSide(
          color: selected ? colors.primary : colors.hairline,
          width: 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? Colors.white : colors.inkSecondary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
