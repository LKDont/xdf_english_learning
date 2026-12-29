import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/db/offline_dictionary.dart';
import '../articles/article_models.dart';
import '../auth/auth_providers.dart';
import 'vocabulary_models.dart';
import 'vocabulary_providers.dart';

/// 生词详情页（严格对齐 `04_vocabulary_list_and_detail.jpg` 右侧：
/// 移除音标旁装饰性喇叭图标，卡片内不放冗余收藏图标，支持顶部删除与底部跳回原文）。
class VocabularyDetailPage extends ConsumerStatefulWidget {
  const VocabularyDetailPage({super.key, required this.item});

  final VocabularyItem item;

  @override
  ConsumerState<VocabularyDetailPage> createState() =>
      _VocabularyDetailPageState();
}

class _VocabularyDetailPageState extends ConsumerState<VocabularyDetailPage> {
  DictionaryEntry? _dictEntry;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDictionaryDetail());
  }

  Future<void> _loadDictionaryDetail() async {
    final entry = await ref
        .read(vocabularyRepositoryProvider)
        .lookupWord(widget.item.word);
    if (mounted) {
      setState(() {
        _dictEntry = entry;
      });
    }
  }

  Future<void> _handleDelete() async {
    final userId = ref.read(authControllerProvider).session?.user.id ?? '';
    await ref
        .read(vocabularyRepositoryProvider)
        .softDeleteWord(
          userId: userId,
          normalizedWord: widget.item.normalizedWord,
        );
    unawaited(
      ref.read(analyticsServiceProvider).track(
        AnalyticsEventNames.wordCollect,
        <String, Object?>{
          'article_id': widget.item.articleId,
          'word': widget.item.normalizedWord,
          'action': 'remove',
          'paragraph_idx': widget.item.paragraphIdx,
        },
      ),
    );
    unawaited(
      ref.read(analyticsServiceProvider).track(
        AnalyticsEventNames.wordCollect,
        <String, Object?>{
          'article_id': widget.item.articleId,
          'word': widget.item.normalizedWord,
          'action': 'remove',
          'paragraph_idx': widget.item.paragraphIdx,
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
          content: Text('已从生词本移除 “${widget.item.word}”'),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    Navigator.of(context).pop(true);
  }

  Future<void> _jumpToArticle() async {
    await AppRouter.pushArticleReader<void>(
      context,
      articleId: widget.item.articleId,
      initialParagraphIdx: widget.item.paragraphIdx,
      highlightWord: widget.item.normalizedWord,
      openSource: 'vocab_jump',
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final item = widget.item;
    final entry = _dictEntry;
    final phonetic = item.phonetic.isNotEmpty
        ? item.phonetic
        : (entry?.phonetic ?? '');
    final partOfSpeech = item.partOfSpeech != 'word'
        ? item.partOfSpeech
        : (entry?.partOfSpeech ?? 'word');
    final meaningZh = item.meaningBody.isNotEmpty
        ? item.meaningBody
        : (entry?.meaningZh ?? item.meaning);
    final meaningEn = entry != null && entry.hitDict ? entry.meaningEn : '';

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        leading: IconButton(
          tooltip: '返回生词本',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('生词详情'),
        actions: <Widget>[
          IconButton(
            key: const Key('vocab_detail_delete_button'),
            tooltip: '删除生词',
            icon: Icon(Icons.delete_outline_rounded, color: colors.inkPrimary),
            onPressed: _handleDelete,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ReadFlowSpacing.pageHorizontal,
            8,
            ReadFlowSpacing.pageHorizontal,
            28,
          ),
          children: <Widget>[
            // 1. 单词主卡（无装饰性喇叭图标、无卡片内冗余收藏图标）
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      item.word,
                      key: const Key('vocab_detail_word'),
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        color: colors.inkPrimary,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (phonetic.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 6),
                      Text(
                        phonetic,
                        style: TextStyle(
                          fontSize: 15,
                          color: colors.inkSecondary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        _MetaTag(label: partOfSpeech, colors: colors),
                        _MetaTag(
                          label:
                              '${item.articleDifficulty} · ${item.categoryLabel}',
                          colors: colors,
                        ),
                        _MetaTag(
                          label: formatCollectedDateLabel(
                            item.record.updatedAt,
                          ),
                          colors: colors,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 2. 中英双语释义卡
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      '释义',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      meaningZh,
                      style: TextStyle(
                        fontSize: 16,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                        color: colors.inkPrimary,
                      ),
                    ),
                    if (meaningEn.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 8),
                      Text(
                        meaningEn,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: colors.inkSecondary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 3. 原文出处卡 + 底部跳回原文主按钮
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Text(
                      '原文出处',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      item.articleTitle,
                      style: ReadFlowTypography.readerTitleStyle(
                        color: colors.inkPrimary,
                        fontSize: 18,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${item.categoryLabel} · ${item.articleDifficulty} · 第 ${item.paragraphIdx + 1} 段',
                      style: ReadFlowTypography.tabularFigures(
                        TextStyle(fontSize: 12.5, color: colors.inkSecondary),
                      ),
                    ),
                    if (item.sentenceContext.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: colors.canvas,
                          borderRadius: ReadFlowRadius.controlBorderRadius,
                          border: Border.all(color: colors.hairline, width: 1),
                        ),
                        child: Text.rich(
                          TextSpan(
                            children: buildHighlightedTextSpans(
                              text: item.sentenceContext,
                              query: item.word,
                              baseStyle: ReadFlowTypography.readerBodyStyle(
                                color: colors.inkPrimary,
                                fontSize: 15,
                                lineHeight: 1.6,
                              ),
                              highlightBg: colors.highlightBg,
                              highlightInk: colors.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    FilledButton(
                      key: const Key('vocab_detail_jump_button'),
                      onPressed: _jumpToArticle,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      child: const Text('跳回原文 →'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MetaTag extends StatelessWidget {
  const _MetaTag({required this.label, required this.colors});

  final String label;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: ReadFlowRadius.chipBorderRadius,
        border: Border.all(color: colors.hairline, width: 1),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.inkSecondary,
        ),
      ),
    );
  }
}
