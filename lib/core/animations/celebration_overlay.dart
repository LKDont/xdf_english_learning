import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'anim_constants.dart';

/// 读完庆祝三段式自绘动效容器（总时长 1200ms，离线零外部依赖）：
/// - Stage 1 (`0.0 ~ 0.35`, `easeOutBack`): 居中卡片从 `0.84 → 1.0` 弹性缩放淡入 + `HapticFeedback.mediumImpact()`；
/// - Stage 2 (`0.15 ~ 0.65`, `easeOutCubic`): 松石绿圆环 `0° → 360°` 闭合 + `PathMetric.extractPath` 动态一笔画勾；
/// - Stage 3 (`0.25 ~ 1.0`): 28 颗低饱和纯色几何礼花粒子按初速度与重力抛物线抛洒旋转后淡出。
class CelebrationDialogMotion extends StatefulWidget {
  const CelebrationDialogMotion({super.key, required this.childBuilder});

  final Widget Function(BuildContext context, Widget celebrationBadge)
  childBuilder;

  @override
  State<CelebrationDialogMotion> createState() =>
      _CelebrationDialogMotionState();
}

class _CelebrationDialogMotionState extends State<CelebrationDialogMotion>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final List<ConfettiParticle> _particles;

  @override
  void initState() {
    super.initState();
    _particles = _generateParticles(count: 28);
    _controller = AnimationController(
      vsync: this,
      duration: AnimConstants.celebrationTotalDuration,
    );
    unawaited(HapticFeedback.mediumImpact());
    unawaited(_controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static List<ConfettiParticle> _generateParticles({required int count}) {
    final rng = math.Random(202605);
    return List<ConfettiParticle>.generate(count, (int index) {
      // 上半圆扇面均匀分布加微扰，呈现舒展抛洒弧线
      final baseAngle = -math.pi * 0.92 + (math.pi * 0.84) * (index / count);
      final angle = baseAngle + (rng.nextDouble() - 0.5) * 0.22;
      final speed = 130.0 + rng.nextDouble() * 145.0;
      return ConfettiParticle(
        vx: math.cos(angle) * speed,
        vy: math.sin(angle) * speed - 45.0,
        gravity: 340.0 + rng.nextDouble() * 120.0,
        initialAngle: rng.nextDouble() * math.pi * 2,
        angularVelocity: (rng.nextDouble() - 0.5) * 10.0,
        size: 5.0 + rng.nextDouble() * 4.5,
        shape: ConfettiShape.values[index % ConfettiShape.values.length],
        colorSlot: index % 3,
      );
    }, growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final palette = <Color>[colors.primary, colors.accent, colors.success];

    final badge = SizedBox(
      key: const Key('celebration_badge_stage'),
      width: 180,
      height: 100,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: RepaintBoundary(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (BuildContext context, Widget? _) {
                  final confettiT = AnimConstants.celebrationConfettiInterval
                      .transform(_controller.value);
                  return CustomPaint(
                    key: const Key('celebration_confetti_paint'),
                    painter: ConfettiPainter(
                      progress: confettiT,
                      particles: _particles,
                      palette: palette,
                    ),
                  );
                },
              ),
            ),
          ),
          RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (BuildContext context, Widget? _) {
                final checkT = AnimConstants.celebrationCheckInterval.transform(
                  _controller.value,
                );
                return SizedBox(
                  width: 68,
                  height: 68,
                  child: CustomPaint(
                    key: const Key('celebration_checkmark_paint'),
                    painter: CelebrationCheckmarkPainter(
                      progress: checkT,
                      ringColor: colors.success,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );

    final content = widget.childBuilder(context, badge);

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _controller,
        child: content,
        builder: (BuildContext context, Widget? builtChild) {
          final cardT = AnimConstants.celebrationCardInterval.transform(
            _controller.value,
          );
          final scale = lerpDouble(0.84, 1.0, cardT)!;
          final opacity = cardT.clamp(0.0, 1.0);
          return Opacity(
            opacity: opacity,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.center,
              child: builtChild,
            ),
          );
        },
      ),
    );
  }
}

/// 完读松石绿圆环 + `PathMetric.extractPath` 动态一笔画勾。
class CelebrationCheckmarkPainter extends CustomPainter {
  const CelebrationCheckmarkPainter({
    required this.progress,
    required this.ringColor,
  });

  final double progress;
  final Color ringColor;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0) {
      return;
    }

    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - 6) / 2;

    // 1. 圆环 0° → 360° 闭合（前 58% 进度）
    final ringT = (p / 0.58).clamp(0.0, 1.0);
    final fillPaint = Paint()
      ..color = ringColor.withValues(alpha: 0.11 * ringT)
      ..style = PaintingStyle.fill;
    canvas.drawCircle(center, radius, fillPaint);

    final ringPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      -math.pi / 2,
      math.pi * 2 * ringT,
      false,
      ringPaint,
    );

    // 2. 通过 PathMetric.extractPath 动态一笔画勾（38% ~ 100% 进度）
    final tickT = ((p - 0.38) / 0.62).clamp(0.0, 1.0);
    if (tickT <= 0.0) {
      return;
    }

    final checkPath = Path()
      ..moveTo(size.width * 0.29, size.height * 0.52)
      ..lineTo(size.width * 0.44, size.height * 0.67)
      ..lineTo(size.width * 0.72, size.height * 0.36);

    final checkPaint = Paint()
      ..color = ringColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final metric in checkPath.computeMetrics()) {
      final extracted = metric.extractPath(0.0, metric.length * tickT);
      canvas.drawPath(extracted, checkPaint);
    }
  }

  @override
  bool shouldRepaint(covariant CelebrationCheckmarkPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.ringColor != ringColor;
  }
}

enum ConfettiShape { rect, circle, capsule }

class ConfettiParticle {
  const ConfettiParticle({
    required this.vx,
    required this.vy,
    required this.gravity,
    required this.initialAngle,
    required this.angularVelocity,
    required this.size,
    required this.shape,
    required this.colorSlot,
  });

  final double vx;
  final double vy;
  final double gravity;
  final double initialAngle;
  final double angularVelocity;
  final double size;
  final ConfettiShape shape;
  final int colorSlot;
}

/// 28 颗纯色几何礼花粒子重力抛洒画笔（严格零渐变）。
class ConfettiPainter extends CustomPainter {
  const ConfettiPainter({
    required this.progress,
    required this.particles,
    required this.palette,
  });

  final double progress;
  final List<ConfettiParticle> particles;
  final List<Color> palette;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    if (p <= 0.0 || p >= 1.0 || palette.isEmpty) {
      return;
    }

    // 模拟 0.9s 物理抛洒时间，后 35% 平滑淡出
    final t = p * 0.9;
    final alpha = p < 0.65 ? 1.0 : ((1.0 - p) / 0.35).clamp(0.0, 1.0);
    final origin = Offset(size.width / 2, size.height * 0.52);

    for (final particle in particles) {
      final dx = particle.vx * t;
      final dy = particle.vy * t + 0.5 * particle.gravity * t * t;
      final pos = origin + Offset(dx, dy);
      final rotation = particle.initialAngle + particle.angularVelocity * t;
      final paint = Paint()
        ..color = palette[particle.colorSlot % palette.length].withValues(
          alpha: alpha * 0.92,
        )
        ..style = PaintingStyle.fill;

      canvas.save();
      canvas.translate(pos.dx, pos.dy);
      canvas.rotate(rotation);

      switch (particle.shape) {
        case ConfettiShape.rect:
          final rect = Rect.fromCenter(
            center: Offset.zero,
            width: particle.size,
            height: particle.size * 0.62,
          );
          canvas.drawRect(rect, paint);
        case ConfettiShape.circle:
          canvas.drawCircle(Offset.zero, particle.size * 0.42, paint);
        case ConfettiShape.capsule:
          final rrect = RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset.zero,
              width: particle.size * 1.15,
              height: particle.size * 0.45,
            ),
            Radius.circular(particle.size * 0.25),
          );
          canvas.drawRRect(rrect, paint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant ConfettiPainter oldDelegate) {
    return oldDelegate.progress != progress;
  }
}
