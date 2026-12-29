import 'dart:math' as math;

/// 单次有效阅读时长结算结果。
class ReadingDurationResult {
  const ReadingDurationResult({
    required this.durationSec,
    required this.maxScrollDepth,
  });

  final int durationSec;
  final double maxScrollDepth;
}

/// 严谨阅读时长计时器（严格对齐技术方案 7.2 节）：
/// - 仅在 App 处于前台 + 阅读页活跃 + 距上次触摸/滚动 `<= 60s`（防挂机）时累计有效时长；
/// - 离开/切后台/切上下篇结算时，若单次有效停留 `< 2s` 判定为误触，返回 `null` 不记有效阅读事件。
class ReadingTimer {
  ReadingTimer({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static const int minValidDurationSeconds = 2;
  static const Duration idleTimeout = Duration(seconds: 60);

  final DateTime Function() _clock;

  bool _started = false;
  bool _isForeground = true;
  bool _isPageActive = true;
  DateTime? _lastTickAt;
  DateTime? _lastInteractionAt;
  int _accumulatedMs = 0;
  double _maxScrollDepth = 0.0;

  double get maxScrollDepth => _maxScrollDepth;

  /// 开始本次阅读计时。
  void start({double initialScrollDepth = 0.0}) {
    final now = _clock();
    _started = true;
    _isForeground = true;
    _isPageActive = true;
    _lastTickAt = now;
    _lastInteractionAt = now;
    _accumulatedMs = 0;
    _maxScrollDepth = initialScrollDepth.clamp(0.0, 1.0);
  }

  /// 记录一次用户触摸/滚动/查词等交互，刷新防挂机窗口并更新最大滚动深度。
  void recordInteraction({double? scrollDepth}) {
    if (!_started) {
      start(initialScrollDepth: scrollDepth ?? 0.0);
      return;
    }
    _accumulateUntilNow();
    final now = _clock();
    _lastInteractionAt = now;
    _lastTickAt = now;
    if (scrollDepth != null) {
      updateScrollDepth(scrollDepth);
    }
  }

  /// 更新本次阅读达到的最大滚动深度（`0.0 ~ 1.0`）。
  void updateScrollDepth(double depth) {
    final clamped = depth.clamp(0.0, 1.0);
    if (clamped > _maxScrollDepth) {
      _maxScrollDepth = clamped;
    }
  }

  /// 响应 App 前后台切换。
  void onForegroundChanged(bool isForeground) {
    if (!_started || _isForeground == isForeground) {
      _isForeground = isForeground;
      return;
    }
    if (!isForeground) {
      _accumulateUntilNow();
      _isForeground = false;
    } else {
      final now = _clock();
      _isForeground = true;
      _lastTickAt = now;
      _lastInteractionAt = now;
    }
  }

  /// 响应页面栈顶活跃状态变化。
  void onPageActiveChanged(bool isActive) {
    if (!_started || _isPageActive == isActive) {
      _isPageActive = isActive;
      return;
    }
    if (!isActive) {
      _accumulateUntilNow();
      _isPageActive = false;
    } else {
      final now = _clock();
      _isPageActive = true;
      _lastTickAt = now;
      _lastInteractionAt = now;
    }
  }

  /// 结算当前累计的有效阅读时长并重置累加器（避免重复结算同一段时间）。
  ///
  /// 若累计有效时长 `< 2s` 返回 `null`（误触过滤）。
  ReadingDurationResult? settle() {
    if (!_started) {
      return null;
    }
    _accumulateUntilNow();
    final seconds = _accumulatedMs ~/ 1000;
    final depth = _maxScrollDepth;

    // 重置本段累计时间，保留 maxScrollDepth 供同页后续恢复继续追踪
    _accumulatedMs = 0;
    final now = _clock();
    _lastTickAt = now;
    _lastInteractionAt = now;

    if (seconds < minValidDurationSeconds) {
      return null;
    }
    return ReadingDurationResult(durationSec: seconds, maxScrollDepth: depth);
  }

  void _accumulateUntilNow() {
    if (!_started ||
        !_isForeground ||
        !_isPageActive ||
        _lastTickAt == null ||
        _lastInteractionAt == null) {
      return;
    }
    final now = _clock();
    final tickStartMs = _lastTickAt!.millisecondsSinceEpoch;
    final nowMs = now.millisecondsSinceEpoch;
    if (nowMs <= tickStartMs) {
      return;
    }

    // 仅计入距上次交互 60 秒内的有效阅读区间，超出 60 秒自动判定挂机暂停
    final activeDeadlineMs =
        _lastInteractionAt!.millisecondsSinceEpoch + idleTimeout.inMilliseconds;
    final effectiveEndMs = math.min(nowMs, activeDeadlineMs);
    if (effectiveEndMs > tickStartMs) {
      _accumulatedMs += effectiveEndMs - tickStartMs;
    }
    _lastTickAt = now;
  }
}
