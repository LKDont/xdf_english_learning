import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'anim_constants.dart';

/// 骨架屏 Shimmer 动效作用域：共享单一循环控制器（1400ms）与 `RepaintBoundary` 隔离重绘。
class ShimmerScope extends StatefulWidget {
  const ShimmerScope({super.key, required this.child});

  final Widget child;

  @override
  State<ShimmerScope> createState() => _ShimmerScopeState();
}

class _ShimmerScopeState extends State<ShimmerScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: AnimConstants.shimmerPeriod,
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? colors.hairline.withValues(alpha: 0.9)
        : colors.hairline.withValues(alpha: 0.78);
    final highlightColor = isDark
        ? colors.surface.withValues(alpha: 0.95)
        : colors.surface;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: widget.child,
        builder: (BuildContext context, Widget? child) {
          final slidePercent = (_controller.value * 2.0) - 1.0;
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (Rect bounds) {
              return LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: <Color>[baseColor, highlightColor, baseColor],
                stops: const <double>[0.15, 0.50, 0.85],
                transform: _SlidingGradientTransform(
                  slidePercent: slidePercent,
                ),
              ).createShader(bounds);
            },
            child: child,
          );
        },
      ),
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  const _SlidingGradientTransform({required this.slidePercent});

  final double slidePercent;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    return Matrix4.translationValues(bounds.width * slidePercent, 0, 0);
  }
}

/// 基础骨架屏占位块（纯色底块，配合外层 [ShimmerScope] 实现无重排扫光）。
class ShimmerBox extends StatelessWidget {
  const ShimmerBox({
    super.key,
    this.width,
    required this.height,
    this.borderRadius = const BorderRadius.all(Radius.circular(8)),
  });

  final double? width;
  final double height;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: colors.hairline,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// 文章卡片骨架屏占位组件。
class ArticleCardShimmerSkeleton extends StatelessWidget {
  const ArticleCardShimmerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: ReadFlowRadius.cardBorderRadius,
        border: Border.all(color: colors.hairline, width: 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          AspectRatio(
            aspectRatio: 16 / 9,
            child: ShimmerBox(
              height: double.infinity,
              borderRadius: BorderRadius.zero,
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
                      ShimmerBox(height: 18),
                      SizedBox(height: 8),
                      ShimmerBox(width: 190, height: 18),
                      SizedBox(height: 12),
                      ShimmerBox(width: 136, height: 14),
                    ],
                  ),
                ),
                SizedBox(width: 14),
                ShimmerBox(
                  width: 46,
                  height: 46,
                  borderRadius: BorderRadius.all(Radius.circular(23)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 文章列表骨架屏占位集合。
class ArticleListShimmerSkeleton extends StatelessWidget {
  const ArticleListShimmerSkeleton({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return ShimmerScope(
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(
          ReadFlowSpacing.pageHorizontal,
          8,
          ReadFlowSpacing.pageHorizontal,
          24,
        ),
        itemCount: itemCount,
        separatorBuilder: (BuildContext context, int index) =>
            const SizedBox(height: ReadFlowSpacing.cardGap),
        itemBuilder: (BuildContext context, int index) =>
            const ArticleCardShimmerSkeleton(),
      ),
    );
  }
}
