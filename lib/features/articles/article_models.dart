import 'package:material_ui/material_ui.dart';

import '../../core/db/app_database.dart';

/// 文章分类定义与中英文映射。
class ArticleCategoryOption {
  const ArticleCategoryOption({required this.code, required this.label});

  final String code;
  final String label;

  static const String all = 'all';
  static const String tech = 'tech';
  static const String business = 'business';
  static const String culture = 'culture';
  static const String daily = 'daily';

  static const List<ArticleCategoryOption> options = <ArticleCategoryOption>[
    ArticleCategoryOption(code: all, label: '全部'),
    ArticleCategoryOption(code: tech, label: '科技'),
    ArticleCategoryOption(code: business, label: '商业'),
    ArticleCategoryOption(code: culture, label: '文化'),
    ArticleCategoryOption(code: daily, label: '日常'),
  ];

  static String labelOf(String code) {
    return switch (code) {
      tech => '科技',
      business => '商业',
      culture => '文化',
      daily => '日常',
      _ => '全部',
    };
  }
}

/// 文章难度筛选选项。
abstract final class ArticleDifficultyOption {
  static const String all = 'all';
  static const List<String> codes = <String>[all, 'A2', 'B1', 'B2', 'C1'];

  static String labelOf(String code) => code == all ? '全部' : code;
}

/// 文章元信息与当前用户阅读进度的组合视图模型。
class ArticleWithProgress {
  const ArticleWithProgress({required this.article, this.progress});

  final ArticleRecord article;
  final ReadingProgressRecord? progress;

  String get id => article.id;

  bool get isCached => article.isCached == 1;

  bool get isCompleted => (progress?.isCompleted ?? 0) == 1;

  double get progressRatio {
    final raw = progress?.progressRatio ?? 0.0;
    if (isCompleted) {
      return 1.0;
    }
    return raw.clamp(0.0, 0.99);
  }

  String get categoryLabel => ArticleCategoryOption.labelOf(article.category);
}

/// 分页查询结果模型。
class ArticlePageResult {
  const ArticlePageResult({
    required this.items,
    required this.hasMore,
    required this.totalCount,
  });

  final List<ArticleWithProgress> items;
  final bool hasMore;
  final int totalCount;
}

/// 全文搜索命中结果模型（含匹配正文片段）。
class ArticleSearchResult {
  const ArticleSearchResult({
    required this.item,
    required this.snippet,
    required this.matchedInContent,
  });

  final ArticleWithProgress item;
  final String snippet;
  final bool matchedInContent;
}

/// 将命中关键词拆分为带底纹高亮的 [TextSpan] 列表（不区分大小写）。
List<TextSpan> buildHighlightedTextSpans({
  required String text,
  required String query,
  required TextStyle baseStyle,
  required Color highlightBg,
  Color? highlightInk,
}) {
  final trimmedQuery = query.trim();
  if (trimmedQuery.isEmpty || text.isEmpty) {
    return <TextSpan>[TextSpan(text: text, style: baseStyle)];
  }

  final lowerText = text.toLowerCase();
  final lowerQuery = trimmedQuery.toLowerCase();
  final spans = <TextSpan>[];

  var start = 0;
  while (start < text.length) {
    final matchIndex = lowerText.indexOf(lowerQuery, start);
    if (matchIndex < 0) {
      spans.add(TextSpan(text: text.substring(start), style: baseStyle));
      break;
    }
    if (matchIndex > start) {
      spans.add(
        TextSpan(text: text.substring(start, matchIndex), style: baseStyle),
      );
    }
    final matchEnd = matchIndex + trimmedQuery.length;
    spans.add(
      TextSpan(
        text: text.substring(matchIndex, matchEnd),
        style: baseStyle.copyWith(
          backgroundColor: highlightBg,
          color: highlightInk ?? baseStyle.color,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    start = matchEnd;
  }

  return spans;
}
