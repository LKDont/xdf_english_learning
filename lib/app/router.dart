import 'package:material_ui/material_ui.dart';

import '../core/animations/interactive_route.dart';
import '../core/db/app_database.dart';
import '../features/reader/article_reader_page.dart';

/// ReadFlow 统一路由入口：封装文章阅读页共享元素与跟手右滑返回路由，及上下篇切换路由。
abstract final class AppRouter {
  /// 推入文章详情阅读页（支持封面/标题共享元素转场与全屏跟手右滑弹簧返回）。
  static Future<T?> pushArticleReader<T>(
    BuildContext context, {
    required String articleId,
    ArticleRecord? initialArticle,
    List<String>? orderedArticleIds,
    int? initialParagraphIdx,
    String? highlightWord,
    String openSource = 'list',
  }) {
    return Navigator.of(context).push<T>(
      InteractiveArticleRoute<T>(
        builder: (BuildContext context) => ArticleReaderPage(
          articleId: articleId,
          initialArticle: initialArticle,
          orderedArticleIds: orderedArticleIds,
          initialParagraphIdx: initialParagraphIdx,
          highlightWord: highlightWord,
          openSource: openSource,
        ),
      ),
    );
  }

  /// 上下篇无缝替换路由（保留跟手右滑返回能力，且不同文章 ID 无 Hero 标签冲突）。
  static Future<T?> replaceArticleReader<T, TO>(
    BuildContext context, {
    required String articleId,
    ArticleRecord? initialArticle,
    List<String>? orderedArticleIds,
    String openSource = 'next_prev',
    TO? result,
  }) {
    return Navigator.of(context).pushReplacement<T, TO>(
      InteractiveArticleRoute<T>(
        builder: (BuildContext context) => ArticleReaderPage(
          articleId: articleId,
          initialArticle: initialArticle,
          orderedArticleIds: orderedArticleIds,
          openSource: openSource,
        ),
      ),
      result: result,
    );
  }
}
