import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'anim_constants.dart';

/// 列表首屏 Stagger 渐入动效容器（`Fade` + 纵向 `+18px → 0`，间隔 `45ms`，时长 `280ms`）。
///
/// 配合调用方维护的 `batchId` 与已播集合使用：仅对当前批次前 6 项尚未播放过的卡片执行入场动画，
/// 滚动加载下一页或上下复用卡片时传入 `shouldAnimate: false` 直接静态呈现，彻底避免复用闪屏。
class StaggerItem extends StatefulWidget {
  const StaggerItem({
    super.key,
    required this.index,
    required this.batchId,
    required this.shouldAnimate,
    required this.child,
    this.onAnimationStarted,
  });

  final int index;
  final int batchId;
  final bool shouldAnimate;
  final Widget child;
  final VoidCallback? onAnimationStarted;

  @override
  State<StaggerItem> createState() => _StaggerItemState();
}

class _StaggerItemState extends State<StaggerItem>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  Timer? _delayTimer;
  bool _animating = false;

  @override
  void initState() {
    super.initState();
    if (_isEligible()) {
      _startStagger();
    }
  }

  @override
  void didUpdateWidget(covariant StaggerItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.batchId != widget.batchId) {
      _delayTimer?.cancel();
      if (_isEligible()) {
        _startStagger();
      } else {
        _animating = false;
        _controller?.value = 1.0;
      }
    }
  }

  @override
  void dispose() {
    _delayTimer?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  bool _isEligible() {
    return widget.shouldAnimate &&
        widget.index >= 0 &&
        widget.index < AnimConstants.staggerMaxFirstScreenCount;
  }

  void _startStagger() {
    _animating = true;
    widget.onAnimationStarted?.call();
    _controller ??= AnimationController(
      vsync: this,
      duration: AnimConstants.staggerItemDuration,
    );
    _controller!.value = 0.0;

    final delay = AnimConstants.staggerStepDelay * widget.index;
    _delayTimer?.cancel();
    if (delay == Duration.zero) {
      unawaited(_controller!.forward());
    } else {
      _delayTimer = Timer(delay, () {
        if (mounted) {
          unawaited(_controller!.forward());
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!_animating || controller == null) {
      return RepaintBoundary(child: widget.child);
    }

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: controller,
        child: widget.child,
        builder: (BuildContext context, Widget? builtChild) {
          final t = Curves.easeOutCubic.transform(
            controller.value.clamp(0.0, 1.0),
          );
          final dy = AnimConstants.staggerTranslateY * (1.0 - t);
          return Opacity(
            opacity: t,
            child: Transform.translate(
              offset: Offset(0, dy),
              child: builtChild,
            ),
          );
        },
      ),
    );
  }
}
