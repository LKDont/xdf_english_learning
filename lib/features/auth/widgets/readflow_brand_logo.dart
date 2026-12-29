import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';

/// ReadFlow 极简矢量书本品牌图标（纯色零渐变：深墨靛蓝 + 暖琥珀橘点缀）。
class ReadFlowBrandLogo extends StatelessWidget {
  const ReadFlowBrandLogo({super.key, this.size = 64});

  final double size;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _ReadFlowLogoPainter(
          primaryColor: colors.primary,
          accentColor: colors.accent,
        ),
      ),
    );
  }
}

class _ReadFlowLogoPainter extends CustomPainter {
  const _ReadFlowLogoPainter({
    required this.primaryColor,
    required this.accentColor,
  });

  final Color primaryColor;
  final Color accentColor;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final strokePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.075
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // 左侧书页
    final leftPage = Path()
      ..moveTo(w * 0.50, h * 0.28)
      ..quadraticBezierTo(w * 0.34, h * 0.18, w * 0.14, h * 0.22)
      ..lineTo(w * 0.14, h * 0.76)
      ..quadraticBezierTo(w * 0.34, h * 0.72, w * 0.50, h * 0.82)
      ..close();
    canvas.drawPath(leftPage, strokePaint);

    // 右侧书页外轮廓（底部留出流动笔触）
    final rightPage = Path()
      ..moveTo(w * 0.50, h * 0.28)
      ..quadraticBezierTo(w * 0.66, h * 0.18, w * 0.84, h * 0.22)
      ..moveTo(w * 0.86, h * 0.42)
      ..lineTo(w * 0.86, h * 0.76)
      ..quadraticBezierTo(w * 0.66, h * 0.72, w * 0.50, h * 0.82);
    canvas.drawPath(rightPage, strokePaint);

    // 左页文字横线
    final linePaint = Paint()
      ..color = primaryColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * 0.055
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(w * 0.24, h * 0.40),
      Offset(w * 0.39, h * 0.42),
      linePaint,
    );
    canvas.drawLine(
      Offset(w * 0.24, h * 0.54),
      Offset(w * 0.39, h * 0.56),
      linePaint,
    );

    // 右页流动曲线（呼应 ReadFlow 的 Flow 意象）
    final flowWave = Path()
      ..moveTo(w * 0.58, h * 0.52)
      ..quadraticBezierTo(w * 0.70, h * 0.44, w * 0.84, h * 0.49)
      ..moveTo(w * 0.58, h * 0.65)
      ..quadraticBezierTo(w * 0.70, h * 0.58, w * 0.82, h * 0.62);
    canvas.drawPath(flowWave, linePaint);

    // 暖琥珀橘圆点点缀
    final accentPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;
    canvas.drawCircle(Offset(w * 0.80, h * 0.33), w * 0.07, accentPaint);
  }

  @override
  bool shouldRepaint(covariant _ReadFlowLogoPainter oldDelegate) {
    return oldDelegate.primaryColor != primaryColor ||
        oldDelegate.accentColor != accentColor;
  }
}
