import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// 桌面端浏览器 H5 居中窄屏壳：
/// 当在 Web 宽屏浏览器（如桌面 Chrome / Edge）中打开时，将应用宽度限制为移动端精读比例，
/// 并同步覆写子树 [MediaQuery.size]，确保封面比例、弹窗、底卡与右滑手势均按受限宽度计算；
/// 当浏览器视口本身较窄（如手机浏览器或窄窗口）时自动无缝退化为全宽展示。
class DesktopWebViewportFrame extends StatelessWidget {
  const DesktopWebViewportFrame({
    super.key,
    required this.child,
    this.maxWidth = defaultMaxWidth,
    this.enabled = kIsWeb,
  });

  /// 桌面端 H5 容器最大宽度（标准大屏手机 430px 宽度，保持紧凑移动端视觉比例）。
  static const double defaultMaxWidth = 430.0;

  static const Key outerBackdropKey = Key('desktop_web_outer_backdrop');
  static const Key viewportContainerKey = Key('desktop_web_viewport_container');

  final Widget child;
  final double maxWidth;
  final bool enabled;

  static Color _resolveBackdropColor(ReadFlowColors colors) {
    if (colors == ReadFlowColors.dark) {
      return const Color(0xFF0C0E12);
    }
    if (colors == ReadFlowColors.sepia) {
      return const Color(0xFFEAE2CE);
    }
    if (colors == ReadFlowColors.light) {
      return const Color(0xFFEFECE6);
    }
    return Color.lerp(colors.canvas, Colors.black, 0.05) ?? colors.canvas;
  }

  @override
  Widget build(BuildContext context) {
    if (!enabled) {
      return child;
    }

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final isConstrained = constraints.maxWidth > maxWidth;
        final effectiveWidth = isConstrained ? maxWidth : constraints.maxWidth;
        final colors = context.readFlowColors;
        final backdropColor = isConstrained
            ? _resolveBackdropColor(colors)
            : colors.canvas;
        final mediaQuery = MediaQuery.of(context);
        final effectiveMediaQuery = isConstrained
            ? mediaQuery.copyWith(
                size: Size(effectiveWidth, constraints.maxHeight),
              )
            : mediaQuery;

        // 无论是否跨过 430px 阈值均保持同一 Widget 树拓扑，防止拖拽改变浏览器窗口大小时卸载重建路由栈
        return ColoredBox(
          key: outerBackdropKey,
          color: backdropColor,
          child: Center(
            child: SizedBox(
              key: viewportContainerKey,
              width: effectiveWidth,
              height: constraints.maxHeight,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: isConstrained
                    ? BoxDecoration(
                        border: Border.symmetric(
                          vertical: BorderSide(
                            color: colors.hairline,
                            width: 1,
                          ),
                        ),
                      )
                    : const BoxDecoration(),
                child: ClipRect(
                  clipBehavior: isConstrained ? Clip.hardEdge : Clip.none,
                  child: MediaQuery(data: effectiveMediaQuery, child: child),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
