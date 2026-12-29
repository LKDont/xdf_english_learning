import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../article_models.dart';
import 'reading_progress_ring.dart';

/// 首页文章卡片（16px 圆角 + 1px hairline 描边 + 零渐变 + 预埋 Hero 锚点）。
class ArticleCard extends StatelessWidget {
  const ArticleCard({super.key, required this.item, required this.onTap});

  final ArticleWithProgress item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final article = item.article;

    return Container(
      key: Key('article_card_${article.id}'),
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Hero(
                tag: 'hero-cover-${article.id}',
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Image.asset(
                    article.coverAsset,
                    fit: BoxFit.cover,
                    errorBuilder:
                        (
                          BuildContext context,
                          Object error,
                          StackTrace? stackTrace,
                        ) {
                          return ColoredBox(
                            color: colors.canvas,
                            child: Center(
                              child: Icon(
                                Icons.menu_book_rounded,
                                color: colors.inkSecondary,
                                size: 32,
                              ),
                            ),
                          );
                        },
                  ),
                ),
              ),
              Padding(
                padding: ReadFlowSpacing.cardInsets,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Hero(
                            tag: 'hero-title-${article.id}',
                            flightShuttleBuilder:
                                (
                                  BuildContext flightContext,
                                  Animation<double> animation,
                                  HeroFlightDirection flightDirection,
                                  BuildContext fromHeroContext,
                                  BuildContext toHeroContext,
                                ) {
                                  return Material(
                                    type: MaterialType.transparency,
                                    child: toHeroContext.widget,
                                  );
                                },
                            child: Material(
                              type: MaterialType.transparency,
                              child: Text(
                                article.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: ReadFlowTypography.readerTitleStyle(
                                  color: colors.inkPrimary,
                                  fontSize: 17,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: <Widget>[
                              Text(
                                '${item.categoryLabel} · ${article.difficulty} · ${article.estimatedMinutes} min',
                                style: ReadFlowTypography.tabularFigures(
                                  TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.inkSecondary,
                                  ),
                                ),
                              ),
                              if (item.isCached)
                                Container(
                                  key: Key('cached_badge_${article.id}'),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.success.withValues(
                                      alpha: 0.12,
                                    ),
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
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    ReadingProgressRing(
                      progressRatio: item.progressRatio,
                      isCompleted: item.isCompleted,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
