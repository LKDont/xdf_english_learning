import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/mock/connectivity_service.dart';
import '../articles/article_models.dart';
import '../auth/auth_providers.dart';
import 'vocabulary_detail_page.dart';
import 'vocabulary_models.dart';
import 'vocabulary_providers.dart';

/// 生词本列表页（严格对齐 `04_vocabulary_list_and_detail.jpg` 左侧）。
class VocabularyListPage extends ConsumerStatefulWidget {
  const VocabularyListPage({super.key});

  @override
  ConsumerState<VocabularyListPage> createState() => _VocabularyListPageState();
}

class _VocabularyListPageState extends ConsumerState<VocabularyListPage> {
  final TextEditingController _searchController = TextEditingController();
  bool _showSearchBar = false;
  String _query = '';
  bool _offlineVocabHitTracked = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      if (ref.read(connectivityProvider) && !_offlineVocabHitTracked) {
        _offlineVocabHitTracked = true;
        unawaited(
          ref.read(analyticsServiceProvider).track(
            AnalyticsEventNames.offlineHit,
            const <String, Object?>{'scene': 'vocab'},
          ),
        );
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearchBar() {
    setState(() {
      _showSearchBar = !_showSearchBar;
      if (!_showSearchBar) {
        _searchController.clear();
        _query = '';
      }
    });
  }

  Future<void> _deleteWord(VocabularyItem item) async {
    final userId = ref.read(authControllerProvider).session?.user.id ?? '';
    await ref
        .read(vocabularyRepositoryProvider)
        .softDeleteWord(userId: userId, normalizedWord: item.normalizedWord);
    unawaited(
      ref.read(analyticsServiceProvider).track(
        AnalyticsEventNames.wordCollect,
        <String, Object?>{
          'article_id': item.articleId,
          'word': item.normalizedWord,
          'action': 'remove',
          'paragraph_idx': item.paragraphIdx,
        },
      ),
    );
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已从生词本移除 “${item.word}”'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _jumpToArticle(VocabularyItem item) async {
    await AppRouter.pushArticleReader<void>(
      context,
      articleId: item.articleId,
      initialParagraphIdx: item.paragraphIdx,
      highlightWord: item.normalizedWord,
      openSource: 'vocab_jump',
    );
  }

  Future<void> _openDetail(VocabularyItem item) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (BuildContext context) => VocabularyDetailPage(item: item),
      ),
    );
  }

  List<VocabularyItem> _filterItems(List<VocabularyItem> items) {
    final trimmed = _query.trim().toLowerCase();
    if (trimmed.isEmpty) {
      return items;
    }
    return items
        .where((VocabularyItem item) {
          return item.word.toLowerCase().contains(trimmed) ||
              item.meaning.toLowerCase().contains(trimmed) ||
              item.sentenceContext.toLowerCase().contains(trimmed);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final vocabAsync = ref.watch(activeVocabularyProvider);
    final allItems = vocabAsync.value ?? const <VocabularyItem>[];
    final filteredItems = _filterItems(allItems);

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
                8,
              ),
              child: Row(
                children: <Widget>[
                  Text(
                    '生词本',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: colors.inkPrimary,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    key: const Key('vocab_count_pill'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: ReadFlowRadius.chipBorderRadius,
                      border: Border.all(color: colors.hairline, width: 1),
                    ),
                    child: Text(
                      '已收藏 ${allItems.length} 词',
                      style: ReadFlowTypography.tabularFigures(
                        TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: colors.inkSecondary,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: const Key('vocab_search_toggle_button'),
                    tooltip: _showSearchBar ? '收起搜索' : '搜索生词',
                    onPressed: _toggleSearchBar,
                    icon: Icon(
                      _showSearchBar
                          ? Icons.close_rounded
                          : Icons.search_rounded,
                      color: colors.inkPrimary,
                      size: 23,
                    ),
                  ),
                ],
              ),
            ),
            if (_showSearchBar)
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  ReadFlowSpacing.pageHorizontal,
                  0,
                  ReadFlowSpacing.pageHorizontal,
                  10,
                ),
                child: TextField(
                  key: const Key('vocab_search_input'),
                  controller: _searchController,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: '搜索单词、释义或例句',
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 20,
                      color: colors.inkSecondary,
                    ),
                    suffixIcon: _query.isNotEmpty
                        ? IconButton(
                            tooltip: '清除',
                            onPressed: () {
                              _searchController.clear();
                              setState(() {
                                _query = '';
                              });
                            },
                            icon: Icon(
                              Icons.close_rounded,
                              size: 18,
                              color: colors.inkSecondary,
                            ),
                          )
                        : null,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                  onChanged: (String value) {
                    setState(() {
                      _query = value;
                    });
                  },
                ),
              ),
            Expanded(
              child: vocabAsync.when(
                loading: () => Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.2,
                      color: colors.primary,
                    ),
                  ),
                ),
                error: (Object error, StackTrace stackTrace) => Center(
                  child: Text(
                    '加载生词本失败',
                    style: TextStyle(color: colors.inkSecondary),
                  ),
                ),
                data: (List<VocabularyItem> _) {
                  if (allItems.isEmpty) {
                    return _buildEmptyState(
                      context,
                      colors,
                      icon: Icons.bookmark_border_rounded,
                      title: '生词本还是空的',
                      subtitle: '阅读英文文章时，长按任意单词即可查词并收藏',
                    );
                  }
                  if (filteredItems.isEmpty) {
                    return _buildEmptyState(
                      context,
                      colors,
                      icon: Icons.search_off_rounded,
                      title: '未找到匹配的生词',
                      subtitle: '试试其他单词、中文释义或例句关键词',
                    );
                  }

                  return ListView.separated(
                    key: const Key('vocab_list_view'),
                    padding: const EdgeInsets.fromLTRB(
                      ReadFlowSpacing.pageHorizontal,
                      6,
                      ReadFlowSpacing.pageHorizontal,
                      24,
                    ),
                    itemCount: filteredItems.length,
                    separatorBuilder: (BuildContext context, int index) =>
                        const SizedBox(height: ReadFlowSpacing.cardGap),
                    itemBuilder: (BuildContext context, int index) {
                      final item = filteredItems[index];
                      return _VocabularyCard(
                        item: item,
                        query: _query,
                        onTap: () => unawaited(_openDetail(item)),
                        onJump: () => unawaited(_jumpToArticle(item)),
                        onDelete: () => unawaited(_deleteWord(item)),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState(
    BuildContext context,
    ReadFlowColors colors, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 42, color: colors.inkSecondary),
            const SizedBox(height: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(color: colors.inkPrimary),
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.inkSecondary),
            ),
          ],
        ),
      ),
    );
  }
}

class _VocabularyCard extends StatelessWidget {
  const _VocabularyCard({
    required this.item,
    required this.query,
    required this.onTap,
    required this.onJump,
    required this.onDelete,
  });

  final VocabularyItem item;
  final String query;
  final VoidCallback onTap;
  final VoidCallback onJump;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;

    return Container(
      key: Key('vocab_card_${item.normalizedWord}'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: ReadFlowRadius.cardBorderRadius,
        border: Border.all(color: colors.hairline, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: buildHighlightedTextSpans(
                            text: item.word,
                            query: query,
                            baseStyle: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              color: colors.inkPrimary,
                            ),
                            highlightBg: colors.highlightBg,
                            highlightInk: colors.inkPrimary,
                          ),
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.canvas,
                        borderRadius: ReadFlowRadius.chipBorderRadius,
                        border: Border.all(color: colors.hairline, width: 1),
                      ),
                      child: Text(
                        item.partOfSpeech,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: colors.inkSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                if (item.phonetic.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    item.phonetic,
                    style: TextStyle(fontSize: 13, color: colors.inkSecondary),
                  ),
                ],
                const SizedBox(height: 8),
                Text.rich(
                  TextSpan(
                    children: buildHighlightedTextSpans(
                      text: item.meaning,
                      query: query,
                      baseStyle: TextStyle(
                        fontSize: 14.5,
                        color: colors.inkPrimary,
                        fontWeight: FontWeight.w500,
                      ),
                      highlightBg: colors.highlightBg,
                      highlightInk: colors.inkPrimary,
                    ),
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (item.sentenceContext.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 6),
                  Text.rich(
                    TextSpan(
                      children: buildHighlightedTextSpans(
                        text: item.sentenceContext,
                        query: query,
                        baseStyle: ReadFlowTypography.readerBodyStyle(
                          color: colors.inkSecondary,
                          fontSize: 13,
                          lineHeight: 1.4,
                        ),
                        highlightBg: colors.highlightBg,
                        highlightInk: colors.inkPrimary,
                      ),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                const SizedBox(height: 10),
                Divider(color: colors.hairline),
                Row(
                  children: <Widget>[
                    TextButton(
                      key: Key('vocab_jump_${item.normalizedWord}'),
                      onPressed: onJump,
                      style: TextButton.styleFrom(
                        foregroundColor: colors.primary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 6,
                        ),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        '跳回原文 →',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      key: Key('vocab_delete_${item.normalizedWord}'),
                      tooltip: '删除生词',
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 36,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: onDelete,
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        size: 19,
                        color: colors.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
