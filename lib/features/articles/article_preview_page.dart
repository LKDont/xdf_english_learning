import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'article_models.dart';

/// 临时文章详情预览占位页（预埋与首页卡片对应的封面/标题 Hero 锚点，待 M4 替换为完整精读阅读器）。
class ArticlePreviewPage extends StatelessWidget {
  const ArticlePreviewPage({super.key, required this.item});

  final ArticleWithProgress item;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final article = item.article;

    return Scaffold(
      body: CustomScrollView(
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Stack(
              children: <Widget>[
                Hero(
                  tag: 'hero-cover-${article.id}',
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Image.asset(
                      article.coverAsset,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 8,
                  left: 12,
                  child: Material(
                    color: colors.surface.withValues(alpha: 0.88),
                    shape: const CircleBorder(),
                    child: IconButton(
                      tooltip: '返回',
                      icon: Icon(
                        Icons.arrow_back_rounded,
                        color: colors.inkPrimary,
                      ),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(
              ReadFlowSpacing.pageHorizontal,
              20,
              ReadFlowSpacing.pageHorizontal,
              32,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        '${item.categoryLabel} · ${article.difficulty} · ${article.estimatedMinutes} min',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.inkSecondary,
                        ),
                      ),
                      if (item.isCached) ...<Widget>[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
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
                  const SizedBox(height: 12),
                  Hero(
                    tag: 'hero-title-${article.id}',
                    child: Material(
                      type: MaterialType.transparency,
                      child: Text(
                        article.title,
                        style: ReadFlowTypography.readerTitleStyle(
                          color: colors.inkPrimary,
                          fontSize: 24,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    article.subtitle,
                    style: Theme.of(context).textTheme.bodyLarge
                        ?.copyWith(color: colors.inkSecondary),
                  ),
                  const SizedBox(height: 18),
                  Divider(color: colors.hairline),
                  const SizedBox(height: 18),
                  Text(
                    item.isCached && article.content.isNotEmpty
                        ? article.content
                        : article.summary,
                    style: ReadFlowTypography.readerBodyStyle(
                      color: colors.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
