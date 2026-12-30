import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'anim_constants.dart';

/// 骨架屏 Shimmer 动效作用域：共享单一循环控制器（1400ms）向下分发进度，
/// 仅对占位块本身施加柔和水平微光扫过，保持卡片底板与 1px hairline 描边干净克制。
class ShimmerScope extends StatefulWidget {
  const ShimmerScope({super.key, required this.child});

  final Widget child;

  /// 获取外层 [ShimmerScope] 共享的扫光动画进度（无外层作用域时返回 null）。
  static Animation<double>? animationOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<_ShimmerScopeInherited>()
        ?.animation;
  }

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
    return RepaintBoundary(
      child: _ShimmerScopeInherited(
        animation: _controller,
        child: widget.child,
      ),
    );
  }
}

class _ShimmerScopeInherited extends InheritedWidget {
  const _ShimmerScopeInherited({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_ShimmerScopeInherited oldWidget) {
    return animation != oldWidget.animation;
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

/// 基础骨架屏占位块：直接通过 [BoxDecoration.gradient] 绘制低对比度柔和水平扫光，
/// 贴合温润纸感杂志风格，同时避免 `ShaderMask` 离屏混合开销。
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // 采用低对比度柔和纸感灰阶，避免纯白强光在卡片上产生刺眼闪烁。
    final baseColor = isDark
        ? colors.hairline
        : Color.lerp(colors.canvas, colors.hairline, 0.72)!;
    final highlightColor = isDark
        ? Color.lerp(colors.hairline, colors.inkSecondary, 0.12)!
        : Color.lerp(colors.surface, colors.canvas, 0.45)!;
    final animation = ShimmerScope.animationOf(context);

    if (animation == null) {
      return Container(
        width: width,
        height: height,
        decoration: BoxDecoration(color: baseColor, borderRadius: borderRadius),
      );
    }

    return AnimatedBuilder(
      animation: animation,
      builder: (BuildContext context, Widget? child) {
        final slidePercent = (animation.value * 2.2) - 0.80;
        return Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: <Color>[baseColor, highlightColor, baseColor],
              stops: const <double>[0.05, 0.50, 0.95],
              transform: _SlidingGradientTransform(slidePercent: slidePercent),
            ),
          ),
        );
      },
    );
  }
}

/// 文章卡片骨架屏占位组件（严格复刻 `ArticleCard` 16:9 封面 + 标题 + 元信息 + 进度环结构）。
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

/// 列表触底分页加载用的紧凑骨架卡片。
class ArticleCardCompactShimmerSkeleton extends StatelessWidget {
  const ArticleCardCompactShimmerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: ReadFlowRadius.cardBorderRadius,
        border: Border.all(color: colors.hairline, width: 1),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: <Widget>[
          ShimmerBox(
            width: 92,
            height: 58,
            borderRadius: BorderRadius.all(Radius.circular(10)),
          ),
          SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                ShimmerBox(height: 15),
                SizedBox(height: 8),
                ShimmerBox(width: 150, height: 15),
                SizedBox(height: 8),
                ShimmerBox(width: 96, height: 12),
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
