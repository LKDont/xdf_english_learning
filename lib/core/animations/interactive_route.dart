import 'dart:async';
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'anim_constants.dart';

/// 共享元素封面 Hero 组件：在飞行动画期间按进度平滑插值圆角（16px ↔ 0px），消除圆角跳变。
class ArticleCoverHero extends StatelessWidget {
  const ArticleCoverHero({
    super.key,
    required this.articleId,
    required this.child,
    this.cardBorderRadius = ReadFlowRadius.card,
  });

  final String articleId;
  final Widget child;
  final double cardBorderRadius;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'hero-cover-$articleId',
      flightShuttleBuilder:
          (
            BuildContext flightContext,
            Animation<double> animation,
            HeroFlightDirection flightDirection,
            BuildContext fromHeroContext,
            BuildContext toHeroContext,
          ) {
            final toHero = toHeroContext.widget as Hero;
            final fromHero = fromHeroContext.widget as Hero;
            final shuttleChild = flightDirection == HeroFlightDirection.push
                ? toHero.child
                : fromHero.child;

            return AnimatedBuilder(
              animation: animation,
              child: shuttleChild,
              builder: (BuildContext context, Widget? builtChild) {
                final topRadius = lerpDouble(
                  cardBorderRadius,
                  0.0,
                  animation.value.clamp(0.0, 1.0),
                )!;
                return RepaintBoundary(
                  child: ClipRRect(
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(topRadius),
                    ),
                    child: builtChild,
                  ),
                );
              },
            );
          },
      child: child,
    );
  }
}

/// 共享元素标题 Hero 组件：外层包裹透明 Material 并使用 `TextStyleTween` 平滑插值字号与色值，
/// 彻底杜绝飞行期间的黄色双下划线与文本溢出闪烁。
class ArticleTitleHero extends StatelessWidget {
  const ArticleTitleHero({
    super.key,
    required this.articleId,
    required this.title,
    required this.style,
    this.maxLines,
    this.overflow,
  });

  final String articleId;
  final String title;
  final TextStyle style;
  final int? maxLines;
  final TextOverflow? overflow;

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: 'hero-title-$articleId',
      flightShuttleBuilder:
          (
            BuildContext flightContext,
            Animation<double> animation,
            HeroFlightDirection flightDirection,
            BuildContext fromHeroContext,
            BuildContext toHeroContext,
          ) {
            final fromTitle = fromHeroContext
                .findAncestorWidgetOfExactType<ArticleTitleHero>();
            final toTitle = toHeroContext
                .findAncestorWidgetOfExactType<ArticleTitleHero>();

            final isPush = flightDirection == HeroFlightDirection.push;
            final cardStyle = isPush
                ? (fromTitle?.style ?? style)
                : (toTitle?.style ?? style);
            final readerStyle = isPush
                ? (toTitle?.style ?? style)
                : (fromTitle?.style ?? style);
            final styleTween = TextStyleTween(
              begin: cardStyle,
              end: readerStyle,
            );

            return Material(
              type: MaterialType.transparency,
              child: AnimatedBuilder(
                animation: animation,
                builder: (BuildContext context, Widget? _) {
                  final t = animation.value.clamp(0.0, 1.0);
                  final interpolatedStyle = styleTween.lerp(t);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Text(
                      title,
                      style: interpolatedStyle,
                      maxLines: t < 0.35 ? 2 : 4,
                      overflow: TextOverflow.ellipsis,
                      softWrap: true,
                    ),
                  );
                },
              ),
            );
          },
      child: Material(
        type: MaterialType.transparency,
        child: Text(
          title,
          maxLines: maxLines,
          overflow: overflow,
          style: style,
        ),
      ),
    );
  }
}

/// 底层页面视差容器：仅在 `InteractiveArticleRoute` 跟手右滑拖拽期间，
/// 随手势进度对底层页面做 `0.96 ↔ 1.0` 合成层微缩放视差；
/// 进入/返回搜索、生词详情等普通 `MaterialPageRoute` 页面时保持 `scale = 1.0`，避免突兀放大感。
///
/// 始终保持 `RepaintBoundary -> Transform.scale -> child` 固定 Widget 树结构，
/// 防止拖拽开始/结束跨越阈值时卸载重建底层 `MainShellPage` 与 `ArticleListPage`
/// （避免首页列表闪屏、滚动位置丢失及入场 Stagger 动效重播）。
class SecondaryRouteParallax extends StatelessWidget {
  const SecondaryRouteParallax({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: InteractiveArticleRoute.interactiveParallaxListenable,
      child: child,
      builder: (BuildContext context, double rawT, Widget? builtChild) {
        final t = rawT.clamp(0.0, 1.0);
        final scale = t <= 0.0001
            ? 1.0
            : lerpDouble(
                1.0,
                AnimConstants.underlyingParallaxMinScale,
                t,
              )!;
        return RepaintBoundary(
          child: Transform.scale(
            scale: scale,
            alignment: Alignment.center,
            child: builtChild,
          ),
        );
      },
    );
  }
}

/// 文章详情页自定义交互路由：
/// 1. `opaque => false` 保留底层列表可见；
/// 2. 常规点击返回时由 `HeroController` 执行完整的封面/标题共享元素飞行；
/// 3. 水平向右主导拖拽直接驱动 `PageRoute.controller.value`（`1.0 → 0.0`），不干扰垂直滚动；
///    超过进度阈值（30%）或速度阈值（800px/s）时保持 `userGestureInProgress` 完成顺滑离场，
///    避免 `Hero` 在拖拽半程介入导致底层列表封面闪烁或瞬移跳动；未达阈值由物理弹簧回弹取消。
class InteractiveArticleRoute<T> extends PageRoute<T> {
  InteractiveArticleRoute({
    required this.builder,
    super.settings,
    this.enableInteractiveDismiss = true,
  });

  final WidgetBuilder builder;
  final bool enableInteractiveDismiss;

  static final ValueNotifier<double> _interactiveParallaxProgress =
      ValueNotifier<double>(0.0);
  static InteractiveArticleRoute<dynamic>? _activeParallaxRoute;

  /// 仅在文章详情页处于手势右滑交互期发出 `0.0 ~ 1.0` 视差进度；其余普通路由始终为 `0.0`。
  static ValueListenable<double> get interactiveParallaxListenable =>
      _interactiveParallaxProgress;

  bool _isInteractiveVisual = false;
  bool _isPointerDragging = false;
  bool _isDismissing = false;
  bool _hasActiveNavigatorGesture = false;
  bool _dismissListenerAttached = false;
  bool _parallaxListenerAttached = false;
  double _dismissStartValue = 1.0;

  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => AnimConstants.routeTransitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      AnimConstants.routeReverseTransitionDuration;

  void _startNavigatorUserGesture() {
    if (_hasActiveNavigatorGesture) {
      return;
    }
    _hasActiveNavigatorGesture = true;
    navigator?.didStartUserGesture();
  }

  void _stopNavigatorUserGesture() {
    if (!_hasActiveNavigatorGesture) {
      return;
    }
    _hasActiveNavigatorGesture = false;
    navigator?.didStopUserGesture();
  }

  void _syncParallaxProgress() {
    if (!identical(_activeParallaxRoute, this)) {
      return;
    }
    final ctrl = controller;
    if (ctrl == null || !_isInteractiveVisual) {
      _interactiveParallaxProgress.value = 0.0;
      return;
    }
    final rawValue = ctrl.value.clamp(0.0, 1.0);
    if (_isDismissing) {
      final dismissProgress = _dismissStartValue <= 0.0001
          ? 1.0
          : (1.0 - (rawValue / _dismissStartValue)).clamp(0.0, 1.0);
      final eased = Curves.easeOutCubic.transform(dismissProgress);
      _interactiveParallaxProgress.value = lerpDouble(
        _dismissStartValue,
        0.0,
        eased,
      )!;
      return;
    }
    _interactiveParallaxProgress.value = rawValue;
  }

  void _activateParallax() {
    _activeParallaxRoute = this;
    if (!_parallaxListenerAttached) {
      controller?.addListener(_syncParallaxProgress);
      _parallaxListenerAttached = true;
    }
    _syncParallaxProgress();
  }

  void _clearParallax() {
    if (_parallaxListenerAttached) {
      controller?.removeListener(_syncParallaxProgress);
      _parallaxListenerAttached = false;
    }
    if (identical(_activeParallaxRoute, this)) {
      _interactiveParallaxProgress.value = 0.0;
      _activeParallaxRoute = null;
    }
  }

  void _handleDismissStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      _detachDismissListener();
      _clearParallax();
      _stopNavigatorUserGesture();
    }
  }

  void _attachDismissListener() {
    if (_dismissListenerAttached) {
      return;
    }
    controller?.addStatusListener(_handleDismissStatus);
    _dismissListenerAttached = true;
  }

  void _detachDismissListener() {
    if (!_dismissListenerAttached) {
      return;
    }
    controller?.removeStatusListener(_handleDismissStatus);
    _dismissListenerAttached = false;
  }

  @override
  void dispose() {
    _detachDismissListener();
    _clearParallax();
    _isPointerDragging = false;
    _isDismissing = false;
    _stopNavigatorUserGesture();
    super.dispose();
  }

  bool get _canStartInteractiveDrag {
    if (isFirst || !isCurrent || _isDismissing) {
      return false;
    }
    if (willHandlePopInternally ||
        popDisposition == RoutePopDisposition.doNotPop) {
      return false;
    }
    final ctrl = controller;
    if (ctrl == null) {
      return false;
    }
    if (ctrl.isAnimating && !_isPointerDragging) {
      return false;
    }
    return true;
  }

  void _startUserDrag() {
    if (_isPointerDragging || _isDismissing || !isCurrent || isFirst) {
      return;
    }
    _isPointerDragging = true;
    _isInteractiveVisual = true;
    _activateParallax();
    _startNavigatorUserGesture();
  }

  void _updateUserDrag(double deltaDx, double screenWidth) {
    final routeController = controller;
    if (!_isPointerDragging || routeController == null || screenWidth <= 0) {
      return;
    }
    final nextValue = (routeController.value - deltaDx / screenWidth).clamp(
      0.0,
      1.0,
    );
    routeController.value = nextValue;
  }

  void _endUserDrag(double velocityPxPerSec, double screenWidth) {
    if (!_isPointerDragging) {
      return;
    }
    _isPointerDragging = false;

    final routeController = controller;
    final currentNavigator = navigator;
    if (routeController == null || currentNavigator == null) {
      _isInteractiveVisual = false;
      _stopNavigatorUserGesture();
      return;
    }

    final dragProgress = 1.0 - routeController.value;
    final shouldDismiss =
        dragProgress > AnimConstants.dragDismissProgressThreshold ||
        velocityPxPerSec > AnimConstants.dragDismissVelocityThreshold;

    if (shouldDismiss) {
      // 遵循 Flutter Cupertino 交互返回规范：保持 `userGestureInProgress == true` 执行 pop，
      // 防止 HeroController 在拖拽半程起飞（会导致底层列表封面隐身闪烁与位置跳变）。
      // 详情页从当前松手位置连续向右滑出淡出，待离场动画完成后再结束手势标记。
      _isDismissing = true;
      _dismissStartValue = routeController.value.clamp(0.0, 1.0);
      _attachDismissListener();
      if (isCurrent) {
        currentNavigator.pop();
      }
      if (routeController.status == AnimationStatus.dismissed) {
        _detachDismissListener();
        _clearParallax();
        _stopNavigatorUserGesture();
      }
      return;
    }

    // 未达阈值：物理弹簧回弹取消（无过冲，质量 1 / 刚度 320 / 阻尼 28）
    final normalizedVelocity = screenWidth > 0
        ? -velocityPxPerSec / screenWidth
        : 0.0;
    final simulation = SpringSimulation(
      AnimConstants.dragCancelSpring,
      routeController.value,
      1.0,
      normalizedVelocity,
    );

    unawaited(
      routeController.animateWith(simulation).whenComplete(() {
        if (_isDismissing || _isPointerDragging) {
          return;
        }
        _stopNavigatorUserGesture();
        if (isActive && !routeController.isDismissed) {
          if (routeController.value >= 0.95) {
            routeController.value = 1.0;
            _isInteractiveVisual = false;
            _clearParallax();
          }
        }
      }),
    );
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    final page = builder(context);
    if (!enableInteractiveDismiss) {
      return page;
    }
    return _InteractiveSwipeBackSurface(
      route: this,
      onStartDrag: _startUserDrag,
      onUpdateDrag: _updateUserDrag,
      onEndDrag: _endUserDrag,
      child: page,
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final screenWidth = MediaQuery.sizeOf(context).width;

    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (BuildContext context, Widget? builtChild) {
        final rawValue = animation.value.clamp(0.0, 1.0);
        final double translateX;
        final double scale;
        final double radius;
        final double scrimOpacity;
        final double pageOpacity;

        if (_isInteractiveVisual && _isDismissing) {
          // 从松手瞬间的精确位置/缩放/圆角/遮罩连续滑出屏幕右侧，零跳变、零闪屏。
          final startP = (1.0 - _dismissStartValue).clamp(0.0, 1.0);
          final startTranslateX =
              startP * screenWidth * AnimConstants.dragMaxTranslateFactor;
          final startScale = lerpDouble(
            1.0,
            AnimConstants.dragMinScale,
            startP,
          )!;
          final startRadius = lerpDouble(
            0.0,
            AnimConstants.dragMaxRadius,
            startP,
          )!;
          final startScrim = lerpDouble(
            AnimConstants.dragMaxScrimOpacity,
            0.0,
            startP,
          )!;
          final dismissProgress = _dismissStartValue <= 0.0001
              ? 1.0
              : (1.0 - (rawValue / _dismissStartValue)).clamp(0.0, 1.0);
          final eased = Curves.easeOutCubic.transform(dismissProgress);

          translateX = lerpDouble(startTranslateX, screenWidth, eased)!;
          scale = lerpDouble(startScale, AnimConstants.dragMinScale, eased)!;
          radius = lerpDouble(startRadius, AnimConstants.dragMaxRadius, eased)!;
          scrimOpacity = lerpDouble(startScrim, 0.0, dismissProgress)!;
          pageOpacity = lerpDouble(
            1.0,
            0.0,
            Curves.easeIn.transform(dismissProgress),
          )!;
        } else if (_isInteractiveVisual) {
          final p = (1.0 - rawValue).clamp(0.0, 1.0);
          translateX = p * screenWidth * AnimConstants.dragMaxTranslateFactor;
          scale = lerpDouble(1.0, AnimConstants.dragMinScale, p)!;
          radius = lerpDouble(0.0, AnimConstants.dragMaxRadius, p)!;
          scrimOpacity = lerpDouble(AnimConstants.dragMaxScrimOpacity, 0.0, p)!;
          pageOpacity = 1.0;
        } else {
          // 标准进出路由转场（320ms / 280ms，Cubic(0.22, 1.0, 0.36, 1.0)）
          final curved = AnimConstants.routeTransitionCurve.transform(rawValue);
          translateX = 0.0;
          scale = lerpDouble(0.96, 1.0, curved)!;
          radius = 0.0;
          scrimOpacity = curved * 0.24;
          pageOpacity = curved;
        }

        // 保持固定 Widget 树结构，确保开始/取消拖拽时绝不卸载重建阅读器 State
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: scrimOpacity),
              ),
            ),
            RepaintBoundary(
              child: Opacity(
                opacity: pageOpacity.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(translateX, 0),
                  child: Transform.scale(
                    scale: scale,
                    alignment: Alignment.center,
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(radius)),
                      clipBehavior: radius > 0.2 ? Clip.antiAlias : Clip.none,
                      child: builtChild,
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 仅响应水平向右主导拖拽的手势拦截壳，不干扰正文上下垂直滚动。
class _InteractiveSwipeBackSurface extends StatefulWidget {
  const _InteractiveSwipeBackSurface({
    required this.route,
    required this.onStartDrag,
    required this.onUpdateDrag,
    required this.onEndDrag,
    required this.child,
  });

  final InteractiveArticleRoute<dynamic> route;
  final VoidCallback onStartDrag;
  final void Function(double deltaDx, double screenWidth) onUpdateDrag;
  final void Function(double velocityPxPerSec, double screenWidth) onEndDrag;
  final Widget child;

  @override
  State<_InteractiveSwipeBackSurface> createState() =>
      _InteractiveSwipeBackSurfaceState();
}

class _InteractiveSwipeBackSurfaceState
    extends State<_InteractiveSwipeBackSurface> {
  bool _trackingRightDrag = false;

  bool _canStartDrag() => widget.route._canStartInteractiveDrag;

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    final dx = details.primaryDelta ?? details.delta.dx;
    if (!_trackingRightDrag) {
      if (dx <= 0 || !_canStartDrag()) {
        return;
      }
      _trackingRightDrag = true;
      widget.onStartDrag();
    }
    final width = MediaQuery.sizeOf(context).width;
    widget.onUpdateDrag(dx, width);
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (!_trackingRightDrag) {
      return;
    }
    _trackingRightDrag = false;
    final width = MediaQuery.sizeOf(context).width;
    widget.onEndDrag(details.velocity.pixelsPerSecond.dx, width);
  }

  void _handleHorizontalDragCancel() {
    if (!_trackingRightDrag) {
      return;
    }
    _trackingRightDrag = false;
    final width = MediaQuery.sizeOf(context).width;
    widget.onEndDrag(0.0, width);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      key: const Key('interactive_article_swipe_surface'),
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: _handleHorizontalDragUpdate,
      onHorizontalDragEnd: _handleHorizontalDragEnd,
      onHorizontalDragCancel: _handleHorizontalDragCancel,
      child: widget.child,
    );
  }
}
