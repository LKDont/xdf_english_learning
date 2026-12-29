import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/mock/connectivity_service.dart';
import '../../core/mock/mock_remote_client.dart';
import '../../core/mock/sync_engine.dart';
import '../auth/auth_providers.dart';
import '../reader/reader_settings_provider.dart';
import 'analytics_debug_page.dart';
import 'profile_providers.dart';

/// 「我的」页面（严格对齐 `05_profile_and_analytics_debug.jpg` 左侧视觉基准）。
class ProfilePage extends ConsumerStatefulWidget {
  const ProfilePage({super.key});

  @override
  ConsumerState<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends ConsumerState<ProfilePage> {
  bool _isSyncing = false;

  String _themeLabel(ReadFlowThemeMode mode) {
    return switch (mode) {
      ReadFlowThemeMode.light => '日间模式',
      ReadFlowThemeMode.sepia => '护眼模式',
      ReadFlowThemeMode.dark => '夜间模式',
    };
  }

  Future<void> _openThemePicker(ReadFlowThemeMode currentMode) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (BuildContext sheetContext) {
        final colors = context.readFlowColors;
        return Container(
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: ReadFlowRadius.bottomSheetBorderRadius,
            border: Border(top: BorderSide(color: colors.hairline, width: 1)),
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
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
                        borderRadius: const BorderRadius.all(
                          Radius.circular(2),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '默认阅读主题',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: colors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: ReadFlowThemeMode.values
                        .map((ReadFlowThemeMode mode) {
                          final swatch = ReadFlowColors.forMode(mode);
                          final selected = mode == currentMode;
                          return Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: InkWell(
                                key: Key('profile_theme_option_${mode.name}'),
                                borderRadius:
                                    ReadFlowRadius.controlBorderRadius,
                                onTap: () {
                                  unawaited(
                                    ref
                                        .read(readerSettingsProvider.notifier)
                                        .setThemeMode(mode),
                                  );
                                  Navigator.of(sheetContext).pop();
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                    horizontal: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: swatch.canvas,
                                    borderRadius:
                                        ReadFlowRadius.controlBorderRadius,
                                    border: Border.all(
                                      color: selected
                                          ? colors.accent
                                          : swatch.hairline,
                                      width: selected ? 2 : 1,
                                    ),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        selected
                                            ? Icons.check_circle_rounded
                                            : Icons.circle_outlined,
                                        size: 18,
                                        color: selected
                                            ? colors.accent
                                            : swatch.inkSecondary,
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        _themeLabel(mode),
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: swatch.inkPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        })
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _handleSyncNow() async {
    if (_isSyncing) {
      return;
    }
    final session = ref.read(authControllerProvider).session;
    if (session == null) {
      return;
    }
    setState(() {
      _isSyncing = true;
    });
    try {
      final summary = await ref
          .read(syncEngineProvider)
          .syncNow(userId: session.user.id, token: session.token);
      if (!mounted) {
        return;
      }
      final String message;
      if (!summary.isSuccess) {
        message = summary.errorMessage ?? '同步未完成，请稍后重试';
      } else if (summary.syncedCount == 0) {
        message = '本地数据已是最新，无需同步';
      } else if (summary.conflictMergedCount > 0) {
        message =
            '同步完成：提交 ${summary.syncedCount} 条（含 ${summary.conflictMergedCount} 条冲突合并）';
      } else {
        message = '同步完成：已提交 ${summary.syncedCount} 条本地变更';
      }
      _showSnack(message);
    } on UnauthorizedException catch (e) {
      if (mounted) {
        _showSnack(e.message);
      }
    } finally {
      if (mounted) {
        setState(() {
          _isSyncing = false;
        });
      }
    }
  }

  void _openAnalyticsDebug() {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (BuildContext context) => const AnalyticsDebugPage(),
      ),
    );
  }

  void _handleOfflineToggle(bool nextOffline) {
    final wasOffline = ref.read(connectivityProvider);
    ref.read(connectivityProvider.notifier).setSimulatedOffline(nextOffline);
    if (wasOffline && !nextOffline) {
      unawaited(ref.read(analyticsServiceProvider).flushNow());
      _showSnack('已恢复在线，正在补报离线埋点');
    } else if (nextOffline) {
      _showSnack('已开启模拟断网 / 飞行模式');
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
    final user = ref.watch(authControllerProvider).session?.user;
    final overview =
        ref.watch(profileOverviewStatsProvider).value ??
        ProfileOverviewStats.empty;
    final queueStats =
        ref.watch(analyticsQueueStatsProvider).value ??
        AnalyticsQueueStats.empty;
    final readerSettings = ref.watch(readerSettingsProvider);
    final isOffline = ref.watch(connectivityProvider);

    final nickname = user?.nickname ?? 'Reader';
    final email = user?.email ?? '';
    final initial = nickname.isNotEmpty ? nickname[0].toUpperCase() : 'R';

    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            ReadFlowSpacing.pageHorizontal,
            14,
            ReadFlowSpacing.pageHorizontal,
            28,
          ),
          children: <Widget>[
            Text(
              '我的',
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: colors.inkPrimary,
              ),
            ),
            const SizedBox(height: 16),

            // 1. 账号信息卡（严格不显示「离线就绪」等技术标记）
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: <Widget>[
                    Container(
                      width: 50,
                      height: 50,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        initial,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 21,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            nickname,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: colors.inkPrimary,
                                ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            email,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colors.inkSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 2. 三栏阅读总览统计卡（实时聚合自 SQLite）
            Card(
              key: const Key('profile_overview_card'),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: 16,
                  horizontal: 8,
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: _OverviewMetricCell(
                        value: '${overview.completedArticlesCount} 篇',
                        label: '已精读',
                        colors: colors,
                      ),
                    ),
                    Container(width: 1, height: 34, color: colors.hairline),
                    Expanded(
                      child: _OverviewMetricCell(
                        value: overview.formattedDuration,
                        label: '累计时长',
                        colors: colors,
                      ),
                    ),
                    Container(width: 1, height: 34, color: colors.hairline),
                    Expanded(
                      child: _OverviewMetricCell(
                        value: '${overview.vocabCount} 词',
                        label: '生词收藏',
                        colors: colors,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: ReadFlowSpacing.cardGap),

            // 3. 设置与调试列表卡
            Card(
              clipBehavior: Clip.antiAlias,
              child: Column(
                children: <Widget>[
                  _ProfileSettingRow(
                    key: const Key('profile_theme_row'),
                    title: '默认阅读主题',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Text(
                          _themeLabel(readerSettings.themeMode),
                          style: TextStyle(
                            fontSize: 13.5,
                            color: colors.inkSecondary,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.inkSecondary,
                        ),
                      ],
                    ),
                    onTap: () =>
                        unawaited(_openThemePicker(readerSettings.themeMode)),
                  ),
                  Divider(color: colors.hairline, indent: 16, endIndent: 16),
                  _ProfileSettingRow(
                    key: const Key('profile_storage_sync_row'),
                    title: '本地离线存储与同步',
                    subtitle:
                        'SQLite 已缓存 ${overview.cachedArticlesCount} 篇 · ${overview.pendingSyncCount} 条待同步',
                    trailing: OutlinedButton(
                      key: const Key('profile_sync_now_button'),
                      onPressed: _isSyncing
                          ? null
                          : () => unawaited(_handleSyncNow()),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(58, 32),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        side: BorderSide(color: colors.hairline),
                        shape: const RoundedRectangleBorder(
                          borderRadius: ReadFlowRadius.chipBorderRadius,
                        ),
                        foregroundColor: colors.primary,
                      ),
                      child: _isSyncing
                          ? SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.primary,
                              ),
                            )
                          : const Text(
                              '同步',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                    ),
                  ),
                  Divider(color: colors.hairline, indent: 16, endIndent: 16),
                  _ProfileSettingRow(
                    key: const Key('profile_analytics_debug_row'),
                    title: '埋点调试与数据分析',
                    subtitle: '查看事件队列与 SQL 统计看板',
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Container(
                          key: const Key('profile_analytics_pending_badge'),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: queueStats.pending > 0
                                ? colors.accent
                                : colors.canvas,
                            borderRadius: ReadFlowRadius.chipBorderRadius,
                            border: queueStats.pending > 0
                                ? null
                                : Border.all(color: colors.hairline),
                          ),
                          child: Text(
                            '${queueStats.pending}',
                            style: ReadFlowTypography.tabularFigures(
                              TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: queueStats.pending > 0
                                    ? Colors.white
                                    : colors.inkSecondary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: colors.inkSecondary,
                        ),
                      ],
                    ),
                    onTap: _openAnalyticsDebug,
                  ),
                  Divider(color: colors.hairline, indent: 16, endIndent: 16),
                  _ProfileSettingRow(
                    key: const Key('profile_offline_row'),
                    title: '模拟断网 / 飞行模式',
                    trailing: Switch(
                      key: const Key('profile_offline_switch'),
                      value: isOffline,
                      activeThumbColor: colors.accent,
                      activeTrackColor: colors.accent.withValues(alpha: 0.28),
                      onChanged: _handleOfflineToggle,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            // 4. 退出登录按钮（清空 Token，完整保留 SQLite 本地学习数据）
            Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: const Key('profile_logout_button'),
                onTap: () {
                  unawaited(ref.read(authControllerProvider.notifier).logout());
                },
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 15),
                  child: Center(
                    child: Text(
                      '退出登录',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFFD64545),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OverviewMetricCell extends StatelessWidget {
  const _OverviewMetricCell({
    required this.value,
    required this.label,
    required this.colors,
  });

  final String value;
  final String label;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ReadFlowTypography.tabularFigures(
            TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: colors.inkPrimary,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: colors.inkSecondary)),
      ],
    );
  }
}

class _ProfileSettingRow extends StatelessWidget {
  const _ProfileSettingRow({
    super.key,
    required this.title,
    required this.trailing,
    this.subtitle,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.inkPrimary,
                  ),
                ),
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: 3),
                  Text(
                    subtitle!,
                    style: ReadFlowTypography.tabularFigures(
                      TextStyle(fontSize: 12.5, color: colors.inkSecondary),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 10),
          trailing,
        ],
      ),
    );

    if (onTap == null) {
      return content;
    }
    return InkWell(onTap: onTap, child: content);
  }
}
