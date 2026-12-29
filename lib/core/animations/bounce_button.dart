import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'anim_constants.dart';

/// 收藏形变弹跳微交互按钮（`340ms` 五段关键帧缩放 `1.0 → 0.78 → 1.24 → 0.96 → 1.0`
/// + `HapticFeedback.lightImpact()` + 8 颗暖琥珀橘微粒与细圆环波纹扩散）。
class BounceBookmarkButton extends StatefulWidget {
  const BounceBookmarkButton({
    super.key,
    required this.isCollected,
    required this.onPressed,
    this.isBusy = false,
    this.tooltip,
    this.iconSize = 26,
  });

  final bool isCollected;
  final VoidCallback? onPressed;
  final bool isBusy;
  final String? tooltip;
  final double iconSize;

  @override
  State<BounceBookmarkButton> createState() => _BounceBookmarkButtonState();
}

class _BounceBookmarkButtonState extends State<BounceBookmarkButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scaleAnimation;
  bool _showBurst = false;
  bool _burstStartedByTap = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: AnimConstants.bookmarkBounceDuration,
    );
    _scaleAnimation = _buildScaleSequence().animate(_controller);
  }

  @override
  void didUpdateWidget(covariant BounceBookmarkButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isCollected != widget.isCollected) {
      if (widget.isCollected && _burstStartedByTap) {
        _burstStartedByTap = false;
        return;
      }
      _burstStartedByTap = false;
      _playBounce(withBurst: widget.isCollected);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  TweenSequence<double> _buildScaleSequence() {
    final scales = AnimConstants.bookmarkBounceScales;
    return TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: scales[0],
          end: scales[1],
        ).chain(CurveTween(curve: Curves.easeIn)),
        weight: 20,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: scales[1],
          end: scales[2],
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 35,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: scales[2],
          end: scales[3],
        ).chain(CurveTween(curve: Curves.easeInOut)),
        weight: 25,
      ),
      TweenSequenceItem<double>(
        tween: Tween<double>(
          begin: scales[3],
          end: scales[4],
        ).chain(CurveTween(curve: Curves.easeOut)),
        weight: 20,
      ),
    ]);
  }

  void _playBounce({required bool withBurst}) {
    _showBurst = withBurst;
    if (withBurst) {
      unawaited(HapticFeedback.lightImpact());
    }
    unawaited(_controller.forward(from: 0.0));
  }

  void _handleTap() {
    if (widget.isBusy || widget.onPressed == null) {
      return;
    }
    if (!widget.isCollected) {
      _burstStartedByTap = true;
      _playBounce(withBurst: true);
    }
    widget.onPressed!.call();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final button = SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? _) {
                if (!_showBurst || !_controller.isAnimating) {
                  return const SizedBox.shrink();
                }
                return CustomPaint(
                  key: const Key('bounce_bookmark_burst_paint'),
                  size: const Size(48, 48),
                  painter: _BookmarkBurstPainter(
                    progress: _controller.value,
                    accentColor: colors.accent,
                  ),
                );
              },
            ),
          ),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _scaleAnimation,
              builder: (BuildContext context, Widget? child) {
                final scale = _controller.isAnimating
                    ? _scaleAnimation.value
                    : 1.0;
                return Transform.scale(scale: scale, child: child);
              },
              child: IconButton(
                tooltip:
                    widget.tooltip ?? (widget.isCollected ? '取消收藏' : '收藏到生词本'),
                onPressed: widget.isBusy ? null : _handleTap,
                icon: Icon(
                  widget.isCollected
                      ? Icons.bookmark_rounded
                      : Icons.bookmark_border_rounded,
                  size: widget.iconSize,
                  color: widget.isCollected
                      ? colors.accent
                      : colors.inkSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return button;
  }
}

class _BookmarkBurstPainter extends CustomPainter {
  const _BookmarkBurstPainter({
    required this.progress,
    required this.accentColor,
  });

  final double progress;
  final Color accentColor;

  static const int _particleCount = 8;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0 || p >= 1.0) {
      return;
    }

    final center = Offset(size.width / 2, size.height / 2);
    final eased = Curves.easeOutCubic.transform(p);
    final fade = (1.0 - p).clamp(0.0, 1.0);

    // 1. 外圈细圆环波纹扩散
    final ringRadius = lerpDouble(9.0, 23.0, eased)!;
    final ringPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.45 * fade)
      ..style = PaintingStyle.stroke
      ..strokeWidth = lerpDouble(1.8, 0.6, eased)!;
    canvas.drawCircle(center, ringRadius, ringPaint);

    // 2. 8 颗暖琥珀橘微粒向外扩散并缩小淡出
    final dotPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.9 * fade)
      ..style = PaintingStyle.fill;
    for (var i = 0; i < _particleCount; i++) {
      final angle = (math.pi * 2 / _particleCount) * i - math.pi / 2;
      final radialOffset = i.isEven ? 24.0 : 20.5;
      final distance = lerpDouble(10.0, radialOffset, eased)!;
      final radius = lerpDouble(2.6, 0.7, p)!;
      final offset = Offset(
        center.dx + math.cos(angle) * distance,
        center.dy + math.sin(angle) * distance,
      );
      canvas.drawCircle(offset, radius, dotPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _BookmarkBurstPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.accentColor != accentColor;
  }
}
