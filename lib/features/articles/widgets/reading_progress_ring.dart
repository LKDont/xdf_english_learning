import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/animations/anim_constants.dart';

/// 圆形阅读进度环（纯色零渐变 + 240ms 平滑插值 + 等宽数字）。
///
/// - `0% ~ 99%`（未完读）：暖琥珀橘 `#E8833A` 进度弧 + 居中百分比；
/// - `100%`（`isCompleted == true` 且 `progressRatio >= 1.0`）：松石绿 `#2E9E76` 满环 + 对勾。
class ReadingProgressRing extends StatelessWidget {
  const ReadingProgressRing({
    super.key,
    required this.progressRatio,
    required this.isCompleted,
    this.size = 46,
    this.strokeWidth = 3.5,
  });

  final double progressRatio;
  final bool isCompleted;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final clampedTarget = isCompleted ? 1.0 : progressRatio.clamp(0.0, 0.99);
    final showCompletedStyle = isCompleted && clampedTarget >= 1.0;

    return RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(end: clampedTarget),
        duration: AnimConstants.progressDuration,
        curve: AnimConstants.progressCurve,
        builder: (BuildContext context, double animatedValue, Widget? child) {
          final percent = showCompletedStyle
              ? 100
              : (animatedValue * 100).round().clamp(0, 99);
          final arcColor = showCompletedStyle ? colors.success : colors.accent;

          return SizedBox(
            width: size,
            height: size,
            child: CustomPaint(
              painter: _ProgressRingPainter(
                progress: animatedValue,
                trackColor: colors.hairline,
                progressColor: arcColor,
                strokeWidth: strokeWidth,
              ),
              child: Center(
                child: showCompletedStyle
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            '100%',
                            style: ReadFlowTypography.tabularFigures(
                              TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                color: colors.success,
                                height: 1.05,
                              ),
                            ),
                          ),
                          Icon(
                            Icons.check_rounded,
                            size: 13,
                            color: colors.success,
                          ),
                        ],
                      )
                    : Text(
                        '$percent%',
                        style: ReadFlowTypography.tabularFigures(
                          TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: percent > 0
                                ? colors.accent
                                : colors.inkSecondary,
                          ),
                        ),
                      ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ProgressRingPainter extends CustomPainter {
  const _ProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.progressColor,
    required this.strokeWidth,
  });

  final double progress;
  final Color trackColor;
  final Color progressColor;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawCircle(center, radius, trackPaint);

    if (progress <= 0) {
      return;
    }

    final progressPaint = Paint()
      ..color = progressColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress.clamp(0.0, 1.0),
      false,
      progressPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _ProgressRingPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.trackColor != trackColor ||
        oldDelegate.progressColor != progressColor ||
        oldDelegate.strokeWidth != strokeWidth;
  }
}
