import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/db/app_database.dart';
import '../../core/mock/connectivity_service.dart';

/// 埋点调试与本地 SQLite 数据分析看板（严格对齐 `05_profile_and_analytics_debug.jpg` 右侧基准）。
class AnalyticsDebugPage extends ConsumerStatefulWidget {
  const AnalyticsDebugPage({super.key});

  @override
  ConsumerState<AnalyticsDebugPage> createState() => _AnalyticsDebugPageState();
}

class _AnalyticsDebugPageState extends ConsumerState<AnalyticsDebugPage> {
  bool _isLoadingSql = true;
  bool _isFlushing = false;
  bool _simulateFailure = false;

  List<DailyReadStat> _dailyStats = const <DailyReadStat>[];
  List<FunnelStepStat> _funnelStats = const <FunnelStepStat>[];
  List<DifficultyAnalysisStat> _difficultyStats =
      const <DifficultyAnalysisStat>[];

  @override
  void initState() {
    super.initState();
    _simulateFailure = ref.read(analyticsServiceProvider).simulateFailure;
    unawaited(_runAllSqlQueries());
  }

  Future<void> _runAllSqlQueries() async {
    setState(() {
      _isLoadingSql = true;
    });
    final queries = ref.read(analyticsQueriesProvider);
    final results = await Future.wait<Object>(<Future<Object>>[
      queries.queryLast7DaysReading(),
      queries.queryReadingFunnel(),
      queries.queryDifficultyStats(),
    ]);
    if (!mounted) {
      return;
    }
    setState(() {
      _dailyStats = results[0] as List<DailyReadStat>;
      _funnelStats = results[1] as List<FunnelStepStat>;
      _difficultyStats = results[2] as List<DifficultyAnalysisStat>;
      _isLoadingSql = false;
    });
  }

  Future<void> _handleFlushNow() async {
    if (_isFlushing) {
      return;
    }
    setState(() {
      _isFlushing = true;
    });
    try {
      final receipt = await ref
          .read(analyticsServiceProvider)
          .flushNow(ignoreBackoff: true);
      await _runAllSqlQueries();
      if (!mounted) {
        return;
      }
      final String msg;
      if (receipt.skippedOffline) {
        msg = '当前处于离线模式，待上报事件已安全暂存于本地';
      } else if (!receipt.succeeded) {
        msg = '批量上报失败：${receipt.errorMessage ?? '网络异常'}（已进入指数退避重试）';
      } else if (receipt.batchSize == 0) {
        msg = '当前无待上报事件';
      } else {
        msg = '批量上报成功：已送达 ${receipt.batchSize} 条事件';
      }
      _showSnack(msg);
    } finally {
      if (mounted) {
        setState(() {
          _isFlushing = false;
        });
      }
    }
  }

  void _showSnack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final networkStatus = ref.watch(networkStatusProvider);
    final isOffline = networkStatus.isOffline;
    final statusLabel = !isOffline
        ? '在线'
        : (networkStatus.systemOffline ? '系统离线' : '模拟离线');
    final statusColor = isOffline ? colors.accent : colors.success;
    final queueStats =
        ref.watch(analyticsQueueStatsProvider).value ??
        AnalyticsQueueStats.empty;
    final recentEvents =
        ref.watch(recentAnalyticsEventsProvider).value ??
        const <AnalyticsEventRecord>[];
    final analyticsService = ref.watch(analyticsServiceProvider);
    final shortSession = ref.watch(sessionManagerProvider).shortSessionId;

    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        leading: IconButton(
          tooltip: '返回',
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text('埋点调试与分析'),
        actions: <Widget>[
          IconButton(
            key: const Key('debug_refresh_sql_button'),
            tooltip: '重跑 SQL 分析',
            icon: Icon(
              Icons.refresh_rounded,
              size: 20,
              color: colors.inkPrimary,
            ),
            onPressed: () => unawaited(_runAllSqlQueries()),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Container(
                key: const Key('debug_network_status_pill'),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: ReadFlowRadius.chipBorderRadius,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: statusColor,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: statusColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ReadFlowSpacing.pageHorizontal,
            8,
            ReadFlowSpacing.pageHorizontal,
            32,
          ),
          children: <Widget>[
            // 1. 队列监控、开关与最近上报回执卡
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Expanded(
                          child: _QueueStatPill(
                            label: '待上报',
                            count: queueStats.pending,
                            color: colors.accent,
                            bgColor: colors.accent.withValues(alpha: 0.13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _QueueStatPill(
                            label: '已上报',
                            count: queueStats.sent,
                            color: colors.success,
                            bgColor: colors.success.withValues(alpha: 0.13),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _QueueStatPill(
                            label: '失败',
                            count: queueStats.failed,
                            color: queueStats.failed > 0
                                ? const Color(0xFFD64545)
                                : colors.inkSecondary,
                            bgColor: queueStats.failed > 0
                                ? const Color(0xFFD64545)
                                      .withValues(alpha: 0.12)
                                : colors.canvas,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: <Widget>[
                        Icon(
                          Icons.fingerprint_rounded,
                          size: 15,
                          color: colors.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '当前会话：$shortSession',
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(
                              fontSize: 12.5,
                              color: colors.inkSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ValueListenableBuilder<UploadReceipt?>(
                      valueListenable: analyticsService.lastReceiptNotifier,
                      builder:
                          (
                            BuildContext context,
                            UploadReceipt? receipt,
                            Widget? _,
                          ) {
                            return _LastReceiptBanner(
                              receipt: receipt,
                              colors: colors,
                            );
                          },
                    ),
                    const SizedBox(height: 10),
                    _DebugSwitchRow(
                      title: '模拟断网 / 离线模式',
                      subtitle: networkStatus.systemOffline
                          ? '当前设备系统已断网'
                          : null,
                      value: networkStatus.simulatedOffline,
                      switchKey: const Key('debug_offline_switch'),
                      onChanged: (bool value) {
                        ref
                            .read(networkStatusProvider.notifier)
                            .setSimulatedOffline(value);
                        if (!value &&
                            !ref.read(networkStatusProvider).isOffline) {
                          unawaited(
                            ref.read(analyticsServiceProvider).flushNow(),
                          );
                        }
                      },
                    ),
                    _DebugSwitchRow(
                      title: '模拟上报失败',
                      value: _simulateFailure,
                      switchKey: const Key('debug_simulate_failure_switch'),
                      onChanged: (bool value) {
                        setState(() {
                          _simulateFailure = value;
                        });
                        ref
                            .read(analyticsServiceProvider)
                            .setSimulateFailure(value);
                      },
                    ),
                    const SizedBox(height: 10),
                    FilledButton(
                      key: const Key('debug_flush_now_button'),
                      onPressed: _isFlushing
                          ? null
                          : () => unawaited(_handleFlushNow()),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(44),
                      ),
                      child: _isFlushing
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('立即批量上报'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 2. SQL 看板 1：近 7 日阅读时长分布
            _DailyReadingBarCard(
              stats: _dailyStats,
              isLoading: _isLoadingSql,
              colors: colors,
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 3. SQL 看板 2：阅读转化漏斗
            _ReadingFunnelCard(
              steps: _funnelStats,
              isLoading: _isLoadingSql,
              colors: colors,
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 4. SQL 看板 3：分难度完读率与生词收藏密度
            _DifficultyAnalysisCard(
              stats: _difficultyStats,
              isLoading: _isLoadingSql,
              colors: colors,
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 5. 最近 30 条事件流明细
            _RecentEventsCard(events: recentEvents, colors: colors),
          ],
        ),
      ),
    );
  }
}

class _QueueStatPill extends StatelessWidget {
  const _QueueStatPill({
    required this.label,
    required this.count,
    required this.color,
    required this.bgColor,
  });

  final String label;
  final int count;
  final Color color;
  final Color bgColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: ReadFlowRadius.chipBorderRadius,
      ),
      child: Center(
        child: Text(
          '$label $count',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ReadFlowTypography.tabularFigures(
            TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

class _LastReceiptBanner extends StatelessWidget {
  const _LastReceiptBanner({required this.receipt, required this.colors});

  final UploadReceipt? receipt;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    final r = receipt;
    final String summaryText;
    final Color statusColor;
    if (r == null) {
      summaryText = '最近一次批量上报：尚无上报记录';
      statusColor = colors.inkSecondary;
    } else {
      final timeStr = _formatClockTime(r.timestampMs);
      if (r.skippedOffline) {
        summaryText = '最近上报 $timeStr · 离线跳过（暂存本地）';
        statusColor = colors.accent;
      } else if (r.succeeded) {
        summaryText = '最近上报 $timeStr · 成功 ${r.batchSize} 条';
        statusColor = colors.success;
      } else {
        summaryText =
            '最近上报 $timeStr · 失败 ${r.batchSize} 条（${r.errorMessage ?? '异常'}）';
        statusColor = const Color(0xFFD64545);
      }
    }

    return Container(
      key: const Key('debug_last_receipt_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: ReadFlowRadius.controlBorderRadius,
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: statusColor,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              summaryText,
              style: ReadFlowTypography.tabularFigures(
                TextStyle(
                  fontSize: 12,
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DebugSwitchRow extends StatelessWidget {
  const _DebugSwitchRow({
    required this.title,
    required this.value,
    required this.switchKey,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final Key switchKey;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Row(
      children: <Widget>[
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                title,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: colors.inkPrimary,
                ),
              ),
              if (subtitle != null) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.accent,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ],
          ),
        ),
        Switch(
          key: switchKey,
          value: value,
          activeThumbColor: colors.accent,
          activeTrackColor: colors.accent.withValues(alpha: 0.28),
          onChanged: onChanged,
        ),
      ],
    );
  }
}

class _DailyReadingBarCard extends StatelessWidget {
  const _DailyReadingBarCard({
    required this.stats,
    required this.isLoading,
    required this.colors,
  });

  final List<DailyReadStat> stats;
  final bool isLoading;
  final ReadFlowColors colors;

  static const List<String> _zhWeekdays = <String>[
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '日',
  ];
  static const List<String> _enWeekdays = <String>[
    'Mon',
    'Tue',
    'Wed',
    'Thu',
    'Fri',
    'Sat',
    'Sun',
  ];

  @override
  Widget build(BuildContext context) {
    final maxSeconds = stats.fold<int>(
      0,
      (int prev, DailyReadStat item) => math.max(prev, item.totalSeconds),
    );
    final totalSeconds = stats.fold<int>(
      0,
      (int prev, DailyReadStat item) => prev + item.totalSeconds,
    );
    final totalReads = stats.fold<int>(
      0,
      (int prev, DailyReadStat item) => prev + item.readCount,
    );

    return Card(
      key: const Key('sql_chart_7days_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '近 7 日阅读时长分布',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.inkPrimary,
                    ),
                  ),
                ),
                Text(
                  '${(totalSeconds / 60).round()}m · $totalReads次',
                  style: ReadFlowTypography.tabularFigures(
                    TextStyle(fontSize: 12, color: colors.inkSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (isLoading)
              const SizedBox(
                height: 112,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: stats
                    .map((DailyReadStat item) {
                      final isPeak =
                          maxSeconds > 0 && item.totalSeconds == maxSeconds;
                      final barHeight = maxSeconds > 0 && item.totalSeconds > 0
                          ? math.max(
                              12.0,
                              (item.totalSeconds / maxSeconds) * 76,
                            )
                          : 6.0;
                      final weekdayIdx = (item.date.weekday - 1).clamp(0, 6);
                      final topLabel = item.totalSeconds == 0
                          ? ''
                          : (item.totalMinutes > 0
                                ? '${item.totalMinutes}m'
                                : '<1m');

                      return Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: <Widget>[
                            SizedBox(
                              height: 96,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: <Widget>[
                                    if (topLabel.isNotEmpty) ...<Widget>[
                                      Text(
                                        topLabel,
                                        maxLines: 1,
                                        softWrap: false,
                                        style:
                                            ReadFlowTypography.tabularFigures(
                                              TextStyle(
                                                fontSize: 11,
                                                fontWeight: isPeak
                                                    ? FontWeight.w700
                                                    : FontWeight.w600,
                                                color: isPeak
                                                    ? colors.accent
                                                    : colors.inkSecondary,
                                              ),
                                            ),
                                      ),
                                      const SizedBox(height: 4),
                                    ],
                                    Container(
                                      width: 22,
                                      height: barHeight,
                                      decoration: BoxDecoration(
                                        color: item.totalSeconds == 0
                                            ? colors.hairline
                                            : (isPeak
                                                  ? colors.accent
                                                  : colors.primary),
                                        borderRadius:
                                            const BorderRadius.vertical(
                                              top: Radius.circular(5),
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              _zhWeekdays[weekdayIdx],
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: isPeak
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                color: isPeak
                                    ? colors.inkPrimary
                                    : colors.inkSecondary,
                              ),
                            ),
                            Text(
                              _enWeekdays[weekdayIdx],
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      );
                    })
                    .toList(growable: false),
              ),
          ],
        ),
      ),
    );
  }
}

class _ReadingFunnelCard extends StatelessWidget {
  const _ReadingFunnelCard({
    required this.steps,
    required this.isLoading,
    required this.colors,
  });

  final List<FunnelStepStat> steps;
  final bool isLoading;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('sql_funnel_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '阅读转化漏斗',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.inkPrimary,
              ),
            ),
            const SizedBox(height: 14),
            if (isLoading)
              const SizedBox(
                height: 90,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else
              ...steps.asMap().entries.map((MapEntry<int, FunnelStepStat> e) {
                final step = e.value;
                final isLast = e.key == steps.length - 1;
                final pct = (step.conversionRate * 100).round();
                return Padding(
                  padding: EdgeInsets.only(bottom: isLast ? 0 : 12),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 64,
                        child: Text(
                          step.label,
                          style: TextStyle(
                            fontSize: 13,
                            color: colors.inkPrimary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 10,
                          child: ClipRRect(
                            borderRadius: const BorderRadius.all(
                              Radius.circular(5),
                            ),
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: ColoredBox(color: colors.hairline),
                                ),
                                Positioned.fill(
                                  child: FractionallySizedBox(
                                    alignment: Alignment.centerLeft,
                                    widthFactor: step.conversionRate.clamp(
                                      0.0,
                                      1.0,
                                    ),
                                    heightFactor: 1.0,
                                    child: ColoredBox(
                                      color: isLast
                                          ? colors.accent
                                          : colors.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      SizedBox(
                        width: 82,
                        child: Text(
                          '$pct% (${step.count})',
                          maxLines: 1,
                          softWrap: false,
                          textAlign: TextAlign.right,
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _DifficultyAnalysisCard extends StatelessWidget {
  const _DifficultyAnalysisCard({
    required this.stats,
    required this.isLoading,
    required this.colors,
  });

  final List<DifficultyAnalysisStat> stats;
  final bool isLoading;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('sql_difficulty_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(
              '分难度完读率与生词收藏密度',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: colors.inkPrimary,
              ),
            ),
            const SizedBox(height: 12),
            if (isLoading)
              const SizedBox(
                height: 80,
                child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
              )
            else ...<Widget>[
              Row(
                children: <Widget>[
                  SizedBox(
                    width: 44,
                    child: Text(
                      '难度',
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '篇均时长',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '完读率',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '篇均生词',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.inkSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Divider(color: colors.hairline),
              ...stats.map((DifficultyAnalysisStat row) {
                final completionPct = (row.completionRate * 100).round();
                final avgDurationLabel = row.avgReadSeconds >= 60
                    ? '${(row.avgReadSeconds / 60).toStringAsFixed(1)}m'
                    : '${row.avgReadSeconds.round()}s';
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  child: Row(
                    children: <Widget>[
                      SizedBox(
                        width: 44,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: colors.canvas,
                            borderRadius: const BorderRadius.all(
                              Radius.circular(6),
                            ),
                            border: Border.all(color: colors.hairline),
                          ),
                          child: Text(
                            row.difficulty,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          avgDurationLabel,
                          textAlign: TextAlign.right,
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(
                              fontSize: 13,
                              color: colors.inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '$completionPct%',
                          textAlign: TextAlign.right,
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(
                              fontSize: 13,
                              color: completionPct > 0
                                  ? colors.success
                                  : colors.inkSecondary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${row.avgVocabPerArticle.toStringAsFixed(1)} 词',
                          textAlign: TextAlign.right,
                          style: ReadFlowTypography.tabularFigures(
                            TextStyle(
                              fontSize: 13,
                              color: colors.inkPrimary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ),
      ),
    );
  }
}

class _RecentEventsCard extends StatelessWidget {
  const _RecentEventsCard({required this.events, required this.colors});

  final List<AnalyticsEventRecord> events;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Card(
      key: const Key('debug_recent_events_card'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '最近事件流（最多 30 条）',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: colors.inkPrimary,
                    ),
                  ),
                ),
                Text(
                  '${events.length} 条',
                  style: ReadFlowTypography.tabularFigures(
                    TextStyle(fontSize: 12, color: colors.inkSecondary),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (events.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: Text(
                  '暂无埋点事件记录',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: colors.inkSecondary),
                ),
              )
            else
              ...events.asMap().entries.map((
                MapEntry<int, AnalyticsEventRecord> entry,
              ) {
                final event = entry.value;
                final isLast = entry.key == events.length - 1;
                final statusColor = switch (event.status) {
                  'sent' => colors.success,
                  'failed' => const Color(0xFFD64545),
                  'sending' => colors.primary,
                  _ => colors.accent,
                };
                final shortSid = event.sessionId.length > 10
                    ? event.sessionId.substring(0, 10)
                    : event.sessionId;
                final payloadPreview = _summarizePayload(event.payloadJson);

                return Column(
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.only(top: 5),
                            child: Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: statusColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 9),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Row(
                                  children: <Widget>[
                                    Expanded(
                                      child: Text(
                                        '${event.eventName} · $shortSid · ${event.status}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style:
                                            ReadFlowTypography.tabularFigures(
                                              TextStyle(
                                                fontSize: 12.5,
                                                fontWeight: FontWeight.w600,
                                                color: colors.inkPrimary,
                                              ),
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Text(
                                      event.retryCount > 0
                                          ? 'r${event.retryCount} ${_formatClockTime(event.ts)}'
                                          : _formatClockTime(event.ts),
                                      style: ReadFlowTypography.tabularFigures(
                                        TextStyle(
                                          fontSize: 11.5,
                                          color: colors.inkSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                if (payloadPreview.isNotEmpty) ...<Widget>[
                                  const SizedBox(height: 2),
                                  Text(
                                    payloadPreview,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: colors.inkSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!isLast) Divider(color: colors.hairline),
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }

  static String _summarizePayload(String payloadJson) {
    try {
      final decoded = jsonDecode(payloadJson);
      if (decoded is Map) {
        return decoded.entries
            .take(3)
            .map((MapEntry<dynamic, dynamic> e) => '${e.key}=${e.value}')
            .join(' · ');
      }
    } on Object {
      // 忽略解析异常，回退原始文本
    }
    return payloadJson;
  }
}

String _formatClockTime(int epochMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(epochMs);
  final h = dt.hour.toString().padLeft(2, '0');
  final m = dt.minute.toString().padLeft(2, '0');
  final s = dt.second.toString().padLeft(2, '0');
  return '$h:$m:$s';
}
