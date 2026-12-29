import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// 前后台切回结果。
class SessionResumeResult {
  const SessionResumeResult({required this.didSplit, required this.sessionId});

  final bool didSplit;
  final String sessionId;
}

/// 埋点会话管理器（严格实现技术方案 7.2 节 30 秒前后台会话切分口径）。
class SessionManager {
  SessionManager({
    Future<SharedPreferences> Function()? prefsFactory,
    Uuid? uuid,
    DateTime Function()? clock,
  }) : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _uuid = uuid ?? const Uuid(),
       _clock = clock ?? DateTime.now;

  static const Duration splitThreshold = Duration(seconds: 30);
  static const String backgroundAtPrefKey = 'readflow_analytics_background_at';

  final Future<SharedPreferences> Function() _prefsFactory;
  final Uuid _uuid;
  final DateTime Function() _clock;

  String? _sessionId;
  int? _backgroundAtMs;

  /// 当前会话 ID（若尚未初始化则自动生成一个新会话）。
  String get currentSessionId => _sessionId ??= _generateSessionId();

  /// 用于 UI 展示的 8 位短会话码。
  String get shortSessionId {
    final raw = currentSessionId.replaceAll('sess_', '');
    return raw.length > 8 ? 'session_${raw.substring(0, 4)}' : 'session_$raw';
  }

  /// 冷启动：必然生成新 `session_id` 并清空旧后台时间戳。
  Future<String> startColdSession() async {
    _sessionId = _generateSessionId();
    _backgroundAtMs = null;
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      try {
        await prefs.remove(backgroundAtPrefKey);
      } on Object catch (error) {
        debugPrint('SessionManager: failed to clear background_at ($error)');
      }
    }
    return _sessionId!;
  }

  /// 进入后台：记录 `background_at` 毫秒时间戳并持久化至 KV。
  Future<void> onEnterBackground() async {
    final nowMs = _clock().millisecondsSinceEpoch;
    _backgroundAtMs = nowMs;
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      try {
        await prefs.setInt(backgroundAtPrefKey, nowMs);
      } on Object catch (error) {
        debugPrint('SessionManager: failed to persist background_at ($error)');
      }
    }
  }

  /// 切回前台：若 `now - background_at > 30s` 则切分新会话；`<= 30s` 延续原会话。
  Future<SessionResumeResult> onReturnForeground() async {
    final nowMs = _clock().millisecondsSinceEpoch;
    var bgMs = _backgroundAtMs;
    if (bgMs == null) {
      final prefs = await _tryGetPrefs();
      bgMs = prefs?.getInt(backgroundAtPrefKey);
    }

    _backgroundAtMs = null;
    final prefs = await _tryGetPrefs();
    if (prefs != null) {
      try {
        await prefs.remove(backgroundAtPrefKey);
      } on Object {
        // 忽略 KV 清理失败
      }
    }

    if (bgMs != null && nowMs - bgMs > splitThreshold.inMilliseconds) {
      _sessionId = _generateSessionId();
      return SessionResumeResult(didSplit: true, sessionId: _sessionId!);
    }

    return SessionResumeResult(didSplit: false, sessionId: currentSessionId);
  }

  String _generateSessionId() {
    final compact = _uuid.v4().replaceAll('-', '');
    return 'sess_${compact.substring(0, 12)}';
  }

  Future<SharedPreferences?> _tryGetPrefs() async {
    try {
      return await _prefsFactory();
    } on Object {
      return null;
    }
  }
}
