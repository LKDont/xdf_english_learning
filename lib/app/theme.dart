import 'package:material_ui/material_ui.dart';

/// ReadFlow 三套阅读与全局视觉主题模式。
enum ReadFlowThemeMode {
  /// 日间模式（默认：温润米白纸）。
  light,

  /// 护眼模式（羊皮纸护眼色）。
  sepia,

  /// 夜间模式（深炭灰）。
  dark,
}

/// 现代杂志精读风色彩 Token 体系（零渐变）。
@immutable
class ReadFlowColors extends ThemeExtension<ReadFlowColors> {
  const ReadFlowColors({
    required this.primary,
    required this.accent,
    required this.success,
    required this.canvas,
    required this.surface,
    required this.inkPrimary,
    required this.inkSecondary,
    required this.hairline,
    required this.highlightBg,
  });

  /// 主色：主按钮、选中 Tab 指示器、底部导航激活态。
  final Color primary;

  /// 强调色：阅读进度环/条、长按取词高亮、收藏图标。
  final Color accent;

  /// 成功色：100% 完读勾、在线状态、读完庆祝环。
  final Color success;

  /// 页面底色。
  final Color canvas;

  /// 卡片、取词底卡、排版设置浮层底色。
  final Color surface;

  /// 一级标题与英文正文墨色。
  final Color inkPrimary;

  /// 音标、摘要、元信息、未选 Tab 辅助色。
  final Color inkSecondary;

  /// 1px 细描边与分割线。
  final Color hairline;

  /// 长按取词与搜索命中高亮底纹。
  final Color highlightBg;

  /// 日间模式（默认）色彩 Token。
  static const ReadFlowColors light = ReadFlowColors(
    primary: Color(0xFF1E3A5F),
    accent: Color(0xFFE8833A),
    success: Color(0xFF2E9E76),
    canvas: Color(0xFFFAF8F5),
    surface: Color(0xFFFFFFFF),
    inkPrimary: Color(0xFF1A202C),
    inkSecondary: Color(0xFF64748B),
    hairline: Color(0xFFEAECEF),
    highlightBg: Color(0xFFFDE4CE),
  );

  /// 护眼模式色彩 Token。
  static const ReadFlowColors sepia = ReadFlowColors(
    primary: Color(0xFF1E3A5F),
    accent: Color(0xFFE8833A),
    success: Color(0xFF2E9E76),
    canvas: Color(0xFFF6F1E3),
    surface: Color(0xFFFFFDF8),
    inkPrimary: Color(0xFF2D2822),
    inkSecondary: Color(0xFF7A6F61),
    hairline: Color(0xFFE6DEC8),
    highlightBg: Color(0xFFFDE4CE),
  );

  /// 夜间模式色彩 Token。
  static const ReadFlowColors dark = ReadFlowColors(
    primary: Color(0xFF5B8DEF),
    accent: Color(0xFFF0944D),
    success: Color(0xFF3FB98C),
    canvas: Color(0xFF15171C),
    surface: Color(0xFF1F232B),
    inkPrimary: Color(0xFFE2E6ED),
    inkSecondary: Color(0xFF94A3B8),
    hairline: Color(0xFF2B303B),
    highlightBg: Color(0xFF3A2A1E),
  );

  static ReadFlowColors forMode(ReadFlowThemeMode mode) {
    return switch (mode) {
      ReadFlowThemeMode.light => light,
      ReadFlowThemeMode.sepia => sepia,
      ReadFlowThemeMode.dark => dark,
    };
  }

  @override
  ReadFlowColors copyWith({
    Color? primary,
    Color? accent,
    Color? success,
    Color? canvas,
    Color? surface,
    Color? inkPrimary,
    Color? inkSecondary,
    Color? hairline,
    Color? highlightBg,
  }) {
    return ReadFlowColors(
      primary: primary ?? this.primary,
      accent: accent ?? this.accent,
      success: success ?? this.success,
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      inkPrimary: inkPrimary ?? this.inkPrimary,
      inkSecondary: inkSecondary ?? this.inkSecondary,
      hairline: hairline ?? this.hairline,
      highlightBg: highlightBg ?? this.highlightBg,
    );
  }

  @override
  ReadFlowColors lerp(
    covariant ThemeExtension<ReadFlowColors>? other,
    double t,
  ) {
    if (other is! ReadFlowColors) {
      return this;
    }
    return ReadFlowColors(
      primary: Color.lerp(primary, other.primary, t) ?? primary,
      accent: Color.lerp(accent, other.accent, t) ?? accent,
      success: Color.lerp(success, other.success, t) ?? success,
      canvas: Color.lerp(canvas, other.canvas, t) ?? canvas,
      surface: Color.lerp(surface, other.surface, t) ?? surface,
      inkPrimary: Color.lerp(inkPrimary, other.inkPrimary, t) ?? inkPrimary,
      inkSecondary:
          Color.lerp(inkSecondary, other.inkSecondary, t) ?? inkSecondary,
      hairline: Color.lerp(hairline, other.hairline, t) ?? hairline,
      highlightBg: Color.lerp(highlightBg, other.highlightBg, t) ?? highlightBg,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ReadFlowColors &&
        other.primary == primary &&
        other.accent == accent &&
        other.success == success &&
        other.canvas == canvas &&
        other.surface == surface &&
        other.inkPrimary == inkPrimary &&
        other.inkSecondary == inkSecondary &&
        other.hairline == hairline &&
        other.highlightBg == highlightBg;
  }

  @override
  int get hashCode => Object.hash(
    primary,
    accent,
    success,
    canvas,
    surface,
    inkPrimary,
    inkSecondary,
    hairline,
    highlightBg,
  );
}

/// 间距规范 Token。
abstract final class ReadFlowSpacing {
  /// 页面水平留白。
  static const double pageHorizontal = 16.0;

  /// 卡片内边距。
  static const double cardPadding = 14.0;

  /// 卡片间距。
  static const double cardGap = 12.0;

  static const EdgeInsets pageHorizontalInsets = EdgeInsets.symmetric(
    horizontal: pageHorizontal,
  );
  static const EdgeInsets cardInsets = EdgeInsets.all(cardPadding);
}

/// 圆角规范 Token。
abstract final class ReadFlowRadius {
  /// 卡片圆角。
  static const double card = 16.0;

  /// 底部弹窗顶圆角。
  static const double bottomSheetTop = 24.0;

  /// 按钮与输入框圆角。
  static const double control = 12.0;

  /// 标签 Chip 圆角。
  static const double chip = 20.0;

  static const BorderRadius cardBorderRadius = BorderRadius.all(
    Radius.circular(card),
  );
  static const BorderRadius bottomSheetBorderRadius = BorderRadius.vertical(
    top: Radius.circular(bottomSheetTop),
  );
  static const BorderRadius controlBorderRadius = BorderRadius.all(
    Radius.circular(control),
  );
  static const BorderRadius chipBorderRadius = BorderRadius.all(
    Radius.circular(chip),
  );
}

/// 字体排版规范 Token 与样式工具。
abstract final class ReadFlowTypography {
  /// 英文文章标题与正文衬线字体。
  static const String serifFontFamily = 'Georgia';
  static const List<String> serifFontFallback = <String>['serif'];

  /// 英文正文 4 档字号（sp）。
  static const List<double> readerFontSizes = <double>[15.0, 17.0, 19.0, 21.0];

  /// 英文正文 3 档行距。
  static const List<double> readerLineHeights = <double>[1.5, 1.75, 2.0];

  static const double defaultReaderFontSize = 17.0;
  static const double defaultReaderLineHeight = 1.75;

  /// 为统计数字、阅读进度与时间戳启用等宽数字特性。
  static TextStyle tabularFigures(TextStyle style) {
    final existing = style.fontFeatures ?? const <FontFeature>[];
    final hasTabular = existing.any((f) => f.feature == 'tnum');
    if (hasTabular) {
      return style;
    }
    return style.copyWith(
      fontFeatures: <FontFeature>[
        ...existing,
        const FontFeature.tabularFigures(),
      ],
    );
  }

  /// 构建英文文章正文衬线排版样式。
  static TextStyle readerBodyStyle({
    required Color color,
    double fontSize = defaultReaderFontSize,
    double lineHeight = defaultReaderLineHeight,
  }) {
    return TextStyle(
      fontFamily: serifFontFamily,
      fontFamilyFallback: serifFontFallback,
      fontSize: fontSize,
      height: lineHeight,
      color: color,
      fontWeight: FontWeight.w400,
    );
  }

  /// 构建英文文章标题衬线样式。
  static TextStyle readerTitleStyle({
    required Color color,
    double fontSize = 24.0,
  }) {
    return TextStyle(
      fontFamily: serifFontFamily,
      fontFamilyFallback: serifFontFallback,
      fontSize: fontSize,
      height: 1.3,
      color: color,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.2,
    );
  }
}

/// 便捷访问当前上下文的 [ReadFlowColors]。
extension ReadFlowThemeContext on BuildContext {
  ReadFlowColors get readFlowColors =>
      Theme.of(this).extension<ReadFlowColors>() ?? ReadFlowColors.light;
}

/// 根据 [ReadFlowThemeMode] 构建完整 [ThemeData]（零渐变、1px hairline 描边）。
ThemeData buildReadFlowTheme(ReadFlowThemeMode mode) {
  final colors = ReadFlowColors.forMode(mode);
  final isDark = mode == ReadFlowThemeMode.dark;
  final brightness = isDark ? Brightness.dark : Brightness.light;
  final onPrimary = isDark ? const Color(0xFF0E1420) : Colors.white;
  final onAccent = isDark ? const Color(0xFF15171C) : Colors.white;

  final colorScheme = ColorScheme(
    brightness: brightness,
    primary: colors.primary,
    onPrimary: onPrimary,
    secondary: colors.accent,
    onSecondary: onAccent,
    tertiary: colors.success,
    onTertiary: Colors.white,
    error: const Color(0xFFD64545),
    onError: Colors.white,
    surface: colors.surface,
    onSurface: colors.inkPrimary,
    onSurfaceVariant: colors.inkSecondary,
    outline: colors.hairline,
    outlineVariant: colors.hairline,
    shadow: Colors.black,
    scrim: Colors.black,
    inverseSurface: isDark ? ReadFlowColors.light.surface : colors.inkPrimary,
    onInverseSurface: isDark ? ReadFlowColors.light.inkPrimary : colors.surface,
    inversePrimary: isDark
        ? ReadFlowColors.light.primary
        : ReadFlowColors.dark.primary,
  );

  final baseTextTheme =
      (isDark ? ThemeData.dark() : ThemeData.light()).textTheme;
  final textTheme = baseTextTheme
      .apply(bodyColor: colors.inkPrimary, displayColor: colors.inkPrimary)
      .copyWith(
        headlineMedium: TextStyle(
          fontSize: 22,
          fontWeight: FontWeight.w600,
          color: colors.inkPrimary,
          height: 1.3,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: colors.inkPrimary,
          height: 1.35,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: colors.inkPrimary,
          height: 1.4,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w400,
          color: colors.inkPrimary,
          height: 1.5,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: colors.inkSecondary,
          height: 1.45,
        ),
        labelLarge: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: colors.inkPrimary,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: colors.inkSecondary,
        ),
      );

  final outlineInputBorder = OutlineInputBorder(
    borderRadius: ReadFlowRadius.controlBorderRadius,
    borderSide: BorderSide(color: colors.hairline, width: 1),
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: colors.canvas,
    canvasColor: colors.canvas,
    dividerColor: colors.hairline,
    splashColor: colors.primary.withValues(alpha: 0.06),
    highlightColor: colors.primary.withValues(alpha: 0.04),
    hoverColor: colors.primary.withValues(alpha: 0.03),
    textTheme: textTheme,
    appBarTheme: AppBarTheme(
      backgroundColor: colors.canvas,
      foregroundColor: colors.inkPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: colors.inkPrimary,
      ),
    ),
    cardTheme: CardThemeData(
      color: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.cardBorderRadius,
        side: BorderSide(color: colors.hairline, width: 1),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.cardBorderRadius,
        side: BorderSide(color: colors.hairline, width: 1),
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.bottomSheetBorderRadius,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: onPrimary,
        elevation: 0,
        shadowColor: Colors.transparent,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const RoundedRectangleBorder(
          borderRadius: ReadFlowRadius.controlBorderRadius,
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: colors.primary,
        foregroundColor: onPrimary,
        elevation: 0,
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const RoundedRectangleBorder(
          borderRadius: ReadFlowRadius.controlBorderRadius,
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: colors.inkPrimary,
        side: BorderSide(color: colors.hairline, width: 1),
        minimumSize: const Size(0, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: const RoundedRectangleBorder(
          borderRadius: ReadFlowRadius.controlBorderRadius,
        ),
        textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: colors.surface,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      hintStyle: TextStyle(color: colors.inkSecondary, fontSize: 14),
      border: outlineInputBorder,
      enabledBorder: outlineInputBorder,
      focusedBorder: OutlineInputBorder(
        borderRadius: ReadFlowRadius.controlBorderRadius,
        borderSide: BorderSide(color: colors.primary, width: 1.5),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: ReadFlowRadius.controlBorderRadius,
        borderSide: BorderSide(color: Color(0xFFD64545), width: 1),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: ReadFlowRadius.controlBorderRadius,
        borderSide: BorderSide(color: Color(0xFFD64545), width: 1.5),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: colors.surface,
      selectedColor: colors.primary,
      disabledColor: colors.canvas,
      labelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: colors.inkSecondary,
      ),
      secondaryLabelStyle: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: onPrimary,
      ),
      side: BorderSide(color: colors.hairline, width: 1),
      shape: const RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.chipBorderRadius,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    ),
    dividerTheme: DividerThemeData(
      color: colors.hairline,
      thickness: 1,
      space: 1,
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: colors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: colors.primary.withValues(alpha: 0.12),
      elevation: 0,
    ),
    extensions: <ThemeExtension<dynamic>>[colors],
  );
}
