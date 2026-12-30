import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/mock/connectivity_service.dart';
import '../auth/auth_providers.dart';
import 'article_models.dart';
import 'article_providers.dart';

/// 全文搜索页：支持本地 SQLite 标题/摘要/已缓存正文检索、关键词内联高亮与最近 10 条持久化搜索历史。
class ArticleSearchPage extends ConsumerStatefulWidget {
  const ArticleSearchPage({super.key});

  @override
  ConsumerState<ArticleSearchPage> createState() => _ArticleSearchPageState();
}

class _ArticleSearchPageState extends ConsumerState<ArticleSearchPage> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  String _query = '';
  bool _isSearching = false;
  List<ArticleSearchResult> _results = const <ArticleSearchResult>[];
  int _searchTicket = 0;

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _executeSearch(
    String rawQuery, {
    bool recordHistory = false,
  }) async {
    final trimmed = rawQuery.trim();
    final ticket = ++_searchTicket;

    setState(() {
      _query = trimmed;
      _isSearching = trimmed.isNotEmpty;
    });

    if (trimmed.isEmpty) {
      setState(() {
        _results = const <ArticleSearchResult>[];
        _isSearching = false;
      });
      return;
    }

    if (recordHistory) {
      await ref.read(searchHistoryProvider.notifier).add(trimmed);
    }

    final session = ref.read(authControllerProvider).session;
    final userId = session?.user.id ?? '';
    final found = await ref
        .read(articleRepositoryProvider)
        .searchArticles(
          userId: userId,
          token: session?.token,
          isOffline: ref.read(connectivityProvider),
          query: trimmed,
        );
    if (!mounted || ticket != _searchTicket) {
      return;
    }

    setState(() {
      _results = found;
      _isSearching = false;
    });
  }

  void _applyHistoryKeyword(String keyword) {
    _controller.text = keyword;
    _controller.selection = TextSelection.collapsed(offset: keyword.length);
    unawaited(_executeSearch(keyword, recordHistory: true));
  }

  Future<void> _openResult(ArticleSearchResult result) async {
    if (_query.isNotEmpty) {
      await ref.read(searchHistoryProvider.notifier).add(_query);
    }
    if (!mounted) {
      return;
    }
    await AppRouter.pushArticleReader<void>(
      context,
      articleId: result.item.id,
      initialArticle: result.item.article,
      openSource: 'search',
    );
    if (!mounted) {
      return;
    }
    unawaited(
      ref.read(articleListControllerProvider.notifier).reloadFromLocal(),
    );
    if (_query.isNotEmpty) {
      unawaited(_executeSearch(_query));
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final history = ref.watch(searchHistoryProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 10, 16, 10),
              child: Row(
                children: <Widget>[
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: Icon(
                      Icons.arrow_back_rounded,
                      color: colors.inkPrimary,
                    ),
                  ),
                  Expanded(
                    child: TextField(
                      key: const Key('article_search_input'),
                      controller: _controller,
                      focusNode: _focusNode,
                      autofocus: true,
                      textInputAction: TextInputAction.search,
                      onChanged: (String value) {
                        unawaited(_executeSearch(value));
                      },
                      onSubmitted: (String value) {
                        unawaited(_executeSearch(value, recordHistory: true));
                      },
                      decoration: InputDecoration(
                        hintText: '搜索英文标题、摘要或已缓存正文',
                        prefixIcon: Icon(
                          Icons.search_rounded,
                          color: colors.inkSecondary,
                          size: 20,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                key: const Key('search_clear_input_button'),
                                tooltip: '清除关键词',
                                onPressed: () {
                                  _controller.clear();
                                  unawaited(_executeSearch(''));
                                },
                                icon: Icon(
                                  Icons.close_rounded,
                                  color: colors.inkSecondary,
                                  size: 18,
                                ),
                              )
                            : null,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Divider(color: colors.hairline),
            Expanded(
              child: _query.isEmpty
                  ? _buildHistorySection(context, history)
                  : _buildResultsSection(context),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHistorySection(BuildContext context, List<String> history) {
    final colors = context.readFlowColors;
    if (history.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.manage_search_rounded,
                size: 40,
                color: colors.inkSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                '输入关键词检索文章',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: colors.inkPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                '支持按标题、摘要与已缓存正文全文搜索',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.inkSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(ReadFlowSpacing.pageHorizontal),
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              '最近搜索',
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontSize: 15, color: colors.inkPrimary),
            ),
            const Spacer(),
            TextButton(
              key: const Key('clear_search_history_button'),
              onPressed: () {
                unawaited(ref.read(searchHistoryProvider.notifier).clear());
              },
              style: TextButton.styleFrom(
                foregroundColor: colors.inkSecondary,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: const Text('清空', style: TextStyle(fontSize: 13)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: history
              .map((String keyword) {
                return Container(
                  key: Key('search_history_chip_$keyword'),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: ReadFlowRadius.chipBorderRadius,
                    border: Border.all(color: colors.hairline, width: 1),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      InkWell(
                        borderRadius: ReadFlowRadius.chipBorderRadius,
                        onTap: () => _applyHistoryKeyword(keyword),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(12, 7, 6, 7),
                          child: Text(
                            keyword,
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      InkWell(
                        key: Key('delete_history_$keyword'),
                        borderRadius: ReadFlowRadius.chipBorderRadius,
                        onTap: () {
                          unawaited(
                            ref
                                .read(searchHistoryProvider.notifier)
                                .remove(keyword),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(2, 7, 10, 7),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: colors.inkSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              })
              .toList(growable: false),
        ),
      ],
    );
  }

  Widget _buildResultsSection(BuildContext context) {
    final colors = context.readFlowColors;

    if (_isSearching) {
      return Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.2,
            color: colors.primary,
          ),
        ),
      );
    }

    if (_results.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            key: const Key('search_empty_state'),
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.search_off_rounded,
                size: 42,
                color: colors.inkSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                '未找到与“$_query”相关的文章',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: colors.inkPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                '试试其他英文关键词或检查拼写',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.inkSecondary),
              ),
            ],
          ),
        ),
      );
    }

    return ListView.separated(
      key: const Key('search_results_list'),
      padding: const EdgeInsets.all(ReadFlowSpacing.pageHorizontal),
      itemCount: _results.length,
      separatorBuilder: (BuildContext context, int index) =>
          const SizedBox(height: ReadFlowSpacing.cardGap),
      itemBuilder: (BuildContext context, int index) {
        final result = _results[index];
        final article = result.item.article;
        return Container(
          key: Key('search_result_${article.id}'),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: ReadFlowRadius.cardBorderRadius,
            border: Border.all(color: colors.hairline, width: 1),
          ),
          clipBehavior: Clip.antiAlias,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => unawaited(_openResult(result)),
              child: Padding(
                padding: ReadFlowSpacing.cardInsets,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text.rich(
                      TextSpan(
                        children: buildHighlightedTextSpans(
                          text: article.title,
                          query: _query,
                          baseStyle: ReadFlowTypography.readerTitleStyle(
                            color: colors.inkPrimary,
                            fontSize: 16.5,
                          ),
                          highlightBg: colors.highlightBg,
                          highlightInk: colors.inkPrimary,
                        ),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text.rich(
                      TextSpan(
                        children: buildHighlightedTextSpans(
                          text: result.snippet,
                          query: _query,
                          baseStyle: TextStyle(
                            fontSize: 13.5,
                            height: 1.45,
                            color: colors.inkSecondary,
                          ),
                          highlightBg: colors.highlightBg,
                          highlightInk: colors.inkPrimary,
                        ),
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: <Widget>[
                        Text(
                          '${result.item.categoryLabel} · ${article.difficulty} · ${article.estimatedMinutes} min',
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(fontSize: 12, color: colors.inkSecondary),
                          ),
                        ),
                        if (result.item.isCached) ...<Widget>[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.success.withValues(alpha: 0.12),
                              borderRadius: const BorderRadius.all(
                                Radius.circular(6),
                              ),
                            ),
                            child: Text(
                              '已缓存',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.success,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
