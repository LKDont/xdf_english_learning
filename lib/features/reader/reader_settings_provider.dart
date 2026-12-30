import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import 'reader_models.dart';

/// 阅读排版设置持久化键名。
abstract final class ReaderSettingsKeys {
  static const String fontSize = 'readflow_reader_font_size_v1';
  static const String lineHeight = 'readflow_reader_line_height_v1';
  static const String themeMode = 'readflow_reader_theme_mode_v1';
}

/// 全局阅读排版偏好控制器（字号/行距/主题实时生效并持久化至 SharedPreferences）。
class ReaderSettingsController extends Notifier<ReaderSettings> {
  bool _disposed = false;
  Future<void>? _loadFuture;

  @override
  ReaderSettings build() {
    _disposed = false;
    _loadFuture = null;
    ref.onDispose(() {
      _disposed = true;
    });
    _loadFuture = Future<void>.microtask(loadFromPrefs);
    unawaited(_loadFuture);
    return const ReaderSettings();
  }

  /// 确保已从本地偏好完成初始排版参数加载（避免阅读页首次恢复滚动位置前字号/行距尚未就绪）。
  Future<void> ensureLoaded() {
    return _loadFuture ??= loadFromPrefs();
  }

  Future<SharedPreferences?> _tryGetPrefs() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  Future<void> loadFromPrefs() async {
    final prefs = await _tryGetPrefs();
    if (prefs == null || _disposed) {
      return;
    }

    final savedFontSize = prefs.getDouble(ReaderSettingsKeys.fontSize);
    final savedLineHeight = prefs.getDouble(ReaderSettingsKeys.lineHeight);
    final savedThemeName = prefs.getString(ReaderSettingsKeys.themeMode);

    final validFontSize =
        savedFontSize != null &&
            ReadFlowTypography.readerFontSizes.contains(savedFontSize)
        ? savedFontSize
        : ReadFlowTypography.defaultReaderFontSize;

    final validLineHeight =
        savedLineHeight != null &&
            ReadFlowTypography.readerLineHeights.contains(savedLineHeight)
        ? savedLineHeight
        : ReadFlowTypography.defaultReaderLineHeight;

    final validTheme = ReadFlowThemeMode.values.firstWhere(
      (ReadFlowThemeMode mode) => mode.name == savedThemeName,
      orElse: () => ReadFlowThemeMode.light,
    );

    if (!_disposed) {
      state = ReaderSettings(
        fontSize: validFontSize,
        lineHeight: validLineHeight,
        themeMode: validTheme,
      );
    }
  }

  Future<void> setFontSize(double fontSize) async {
    if (!ReadFlowTypography.readerFontSizes.contains(fontSize)) {
      return;
    }
    state = state.copyWith(fontSize: fontSize);
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      await prefs.setDouble(ReaderSettingsKeys.fontSize, fontSize);
    }
  }

  Future<void> setLineHeight(double lineHeight) async {
    if (!ReadFlowTypography.readerLineHeights.contains(lineHeight)) {
      return;
    }
    state = state.copyWith(lineHeight: lineHeight);
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      await prefs.setDouble(ReaderSettingsKeys.lineHeight, lineHeight);
    }
  }

  Future<void> setThemeMode(ReadFlowThemeMode mode) async {
    state = state.copyWith(themeMode: mode);
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      await prefs.setString(ReaderSettingsKeys.themeMode, mode.name);
    }
  }
}

final NotifierProvider<ReaderSettingsController, ReaderSettings>
readerSettingsProvider =
    NotifierProvider<ReaderSettingsController, ReaderSettings>(
      ReaderSettingsController.new,
    );
