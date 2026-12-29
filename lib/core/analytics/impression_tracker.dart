import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 单条满足曝光口径的列表卡片记录。
class ImpressionRecord {
  const ImpressionRecord({
    required this.articleId,
    required this.position,
    required this.category,
    required this.difficulty,
    required this.tab,
  });

  final String articleId;
  final int position;
  final String category;
  final String difficulty;
  final String tab;
}

/// 列表卡片曝光判定器（严格对齐技术方案 7.2 节）：
/// - 可见面积 `>= 50%` 且连续停留 `>= 500ms` 触发一次 `article_list_expose`；
/// - 同一 `session_id` + 同一筛选维度（`category + difficulty`）下对同一 `article_id` 去重。
class ImpressionTracker {
  ImpressionTracker({
    required this.onExpose,
    this.minVisibleFraction = 0.50,
    this.minDwellDuration = const Duration(milliseconds: 500),
  });

  final void Function(ImpressionRecord record) onExpose;
  final double minVisibleFraction;
  final Duration minDwellDuration;

  final Set<String> _exposedKeys = <String>{};
  final Map<String, Timer> _pendingTimers = <String, Timer>{};

  static String _dedupKey({
    required String sessionId,
    required String filterKey,
    required String articleId,
  }) => '$sessionId|$filterKey|$articleId';

  /// 更新某个列表项的当前可见比例（`0.0 ~ 1.0`）。
  void updateVisibility({
    required String sessionId,
    required String filterKey,
    required String articleId,
    required int position,
    required String category,
    required String difficulty,
    required double visibleFraction,
  }) {
    final key = _dedupKey(
      sessionId: sessionId,
      filterKey: filterKey,
      articleId: articleId,
    );
    if (_exposedKeys.contains(key)) {
      return;
    }

    if (visibleFraction >= minVisibleFraction) {
      if (_pendingTimers.containsKey(key)) {
        return;
      }
      _pendingTimers[key] = Timer(minDwellDuration, () {
        _pendingTimers.remove(key);
        if (_exposedKeys.add(key)) {
          onExpose(
            ImpressionRecord(
              articleId: articleId,
              position: position,
              category: category,
              difficulty: difficulty,
              tab: filterKey,
            ),
          );
        }
      });
    } else {
      _pendingTimers.remove(key)?.cancel();
    }
  }

  /// 取消某卡片尚未触发的停留计时（例如卡片滑出视口或销毁时）。
  void cancelPending({
    required String sessionId,
    required String filterKey,
    required String articleId,
  }) {
    final key = _dedupKey(
      sessionId: sessionId,
      filterKey: filterKey,
      articleId: articleId,
    );
    _pendingTimers.remove(key)?.cancel();
  }

  /// 清理所有尚未触发的曝光计时器。
  void dispose() {
    for (final timer in _pendingTimers.values) {
      timer.cancel();
    }
    _pendingTimers.clear();
  }
}

/// 轻量卡片可见面积监测容器：基于 `ScrollPosition` 监听与 `RenderBox` 视口相交计算可见比例，
/// 零三方依赖、零布局重排，销毁时自动取消挂起计时器。
class ImpressionVisibilityDetector extends StatefulWidget {
  const ImpressionVisibilityDetector({
    super.key,
    required this.tracker,
    required this.sessionId,
    required this.filterKey,
    required this.articleId,
    required this.position,
    required this.category,
    required this.difficulty,
    required this.child,
  });

  final ImpressionTracker tracker;
  final String sessionId;
  final String filterKey;
  final String articleId;
  final int position;
  final String category;
  final String difficulty;
  final Widget child;

  @override
  State<ImpressionVisibilityDetector> createState() =>
      _ImpressionVisibilityDetectorState();
}

class _ImpressionVisibilityDetectorState
    extends State<ImpressionVisibilityDetector> {
  ScrollPosition? _scrollPosition;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureVisibility());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPosition = Scrollable.maybeOf(context)?.position;
    if (_scrollPosition != nextPosition) {
      _scrollPosition?.removeListener(_measureVisibility);
      _scrollPosition = nextPosition;
      _scrollPosition?.addListener(_measureVisibility);
    }
  }

  @override
  void didUpdateWidget(covariant ImpressionVisibilityDetector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.articleId != widget.articleId ||
        oldWidget.filterKey != widget.filterKey ||
        oldWidget.sessionId != widget.sessionId) {
      oldWidget.tracker.cancelPending(
        sessionId: oldWidget.sessionId,
        filterKey: oldWidget.filterKey,
        articleId: oldWidget.articleId,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => _measureVisibility());
    }
  }

  @override
  void dispose() {
    _scrollPosition?.removeListener(_measureVisibility);
    widget.tracker.cancelPending(
      sessionId: widget.sessionId,
      filterKey: widget.filterKey,
      articleId: widget.articleId,
    );
    super.dispose();
  }

  void _measureVisibility() {
    if (!mounted) {
      return;
    }
    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null || !renderBox.attached || !renderBox.hasSize) {
      return;
    }
    final size = renderBox.size;
    if (size.height <= 0 || size.width <= 0) {
      return;
    }

    final itemTopLeft = renderBox.localToGlobal(Offset.zero);
    final itemRect = itemTopLeft & size;

    final scrollableBox =
        Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final Rect viewportRect;
    if (scrollableBox != null &&
        scrollableBox.attached &&
        scrollableBox.hasSize) {
      viewportRect =
          scrollableBox.localToGlobal(Offset.zero) & scrollableBox.size;
    } else {
      final screen = MediaQuery.sizeOf(context);
      viewportRect = Offset.zero & screen;
    }

    final intersection = itemRect.intersect(viewportRect);
    final visibleArea = (intersection.width > 0 && intersection.height > 0)
        ? intersection.width * intersection.height
        : 0.0;
    final totalArea = math.max(1.0, itemRect.width * itemRect.height);
    final fraction = (visibleArea / totalArea).clamp(0.0, 1.0);

    widget.tracker.updateVisibility(
      sessionId: widget.sessionId,
      filterKey: widget.filterKey,
      articleId: widget.articleId,
      position: widget.position,
      category: widget.category,
      difficulty: widget.difficulty,
      visibleFraction: fraction,
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
