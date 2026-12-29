import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../reader_settings_provider.dart';

/// 阅读排版设置底部弹窗（对齐 `03_article_reader_all_states.jpg` 中间态）。
class TypographySettingsSheet extends ConsumerWidget {
  const TypographySettingsSheet({
    super.key,
    required this.readSeconds,
    required this.progressRatio,
    required this.isCompleted,
  });

  final int readSeconds;
  final double progressRatio;
  final bool isCompleted;

  static const List<(double, String)> _fontSizeOptions = <(double, String)>[
    (15.0, '小'),
    (17.0, '标准'),
    (19.0, '大'),
    (21.0, '特大'),
  ];

  static const List<(double, String)> _lineHeightOptions = <(double, String)>[
    (1.5, '紧凑'),
    (1.75, '舒适'),
    (2.0, '宽松'),
  ];

  static const List<(ReadFlowThemeMode, String)> _themeOptions =
      <(ReadFlowThemeMode, String)>[
        (ReadFlowThemeMode.light, '日间'),
        (ReadFlowThemeMode.sepia, '护眼'),
        (ReadFlowThemeMode.dark, '夜间'),
      ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(readerSettingsProvider);
    final theme = buildReadFlowTheme(settings.themeMode);
    final colors = ReadFlowColors.forMode(settings.themeMode);
    final minutes = (readSeconds / 60).floor();
    final percent = isCompleted
        ? 100
        : (progressRatio * 100).round().clamp(0, 99);

    return Theme(
      data: theme,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: ReadFlowRadius.bottomSheetBorderRadius,
          border: Border(top: BorderSide(color: colors.hairline, width: 1)),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.hairline,
                      borderRadius: const BorderRadius.all(Radius.circular(2)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '阅读排版设置',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: colors.inkPrimary,
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  '字号',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: _fontSizeOptions
                      .map(((double, String) item) {
                        final size = item.$1;
                        final label = item.$2;
                        final selected = settings.fontSize == size;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _OptionPillButton(
                              key: Key('font_size_${size.toInt()}'),
                              label: label,
                              selected: selected,
                              colors: colors,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(readerSettingsProvider.notifier)
                                      .setFontSize(size),
                                );
                              },
                            ),
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
                const SizedBox(height: 18),
                Text(
                  '行距',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: _lineHeightOptions
                      .map(((double, String) item) {
                        final height = item.$1;
                        final label = item.$2;
                        final selected = settings.lineHeight == height;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _OptionPillButton(
                              key: Key('line_height_$height'),
                              label: label,
                              selected: selected,
                              colors: colors,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(readerSettingsProvider.notifier)
                                      .setLineHeight(height),
                                );
                              },
                            ),
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
                const SizedBox(height: 18),
                Text(
                  '阅读主题',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: colors.inkSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: _themeOptions
                      .map(((ReadFlowThemeMode, String) item) {
                        final mode = item.$1;
                        final label = item.$2;
                        final preview = ReadFlowColors.forMode(mode);
                        final selected = settings.themeMode == mode;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: _ThemeSwatchCard(
                              key: Key('reader_theme_${mode.name}'),
                              label: label,
                              previewColors: preview,
                              hostColors: colors,
                              selected: selected,
                              onTap: () {
                                unawaited(
                                  ref
                                      .read(readerSettingsProvider.notifier)
                                      .setThemeMode(mode),
                                );
                              },
                            ),
                          ),
                        );
                      })
                      .toList(growable: false),
                ),
                const SizedBox(height: 20),
                Divider(color: colors.hairline),
                const SizedBox(height: 12),
                Text(
                  '已阅读 $minutes 分钟 · 进度 $percent%',
                  textAlign: TextAlign.center,
                  style: ReadFlowTypography.tabularFigures(
                    TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: colors.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OptionPillButton extends StatelessWidget {
  const _OptionPillButton({
    super.key,
    required this.label,
    required this.selected,
    required this.colors,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final ReadFlowColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? colors.accent.withValues(alpha: 0.14) : colors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.controlBorderRadius,
        side: BorderSide(
          color: selected ? colors.accent : colors.hairline,
          width: selected ? 1.5 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 40,
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 14,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                color: selected ? colors.accent : colors.inkPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ThemeSwatchCard extends StatelessWidget {
  const _ThemeSwatchCard({
    super.key,
    required this.label,
    required this.previewColors,
    required this.hostColors,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final ReadFlowColors previewColors;
  final ReadFlowColors hostColors;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: previewColors.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.controlBorderRadius,
        side: BorderSide(
          color: selected ? hostColors.accent : previewColors.hairline,
          width: selected ? 1.8 : 1,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 76,
          child: Stack(
            children: <Widget>[
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 28,
                      height: 4,
                      decoration: BoxDecoration(
                        color: previewColors.inkPrimary.withValues(alpha: 0.65),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Container(
                      width: 20,
                      height: 3,
                      decoration: BoxDecoration(
                        color: previewColors.inkSecondary.withValues(
                          alpha: 0.55,
                        ),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: previewColors.inkPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              if (selected)
                Positioned(
                  top: 6,
                  right: 6,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: hostColors.accent,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.check_rounded,
                      size: 12,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
