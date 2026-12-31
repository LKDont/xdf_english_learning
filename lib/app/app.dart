import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/analytics/analytics_models.dart';
import '../core/analytics/analytics_providers.dart';
import '../core/mock/connectivity_service.dart';
import '../features/auth/auth_providers.dart';
import '../features/auth/login_page.dart';
import '../features/auth/widgets/readflow_brand_logo.dart';
import 'desktop_web_frame.dart';
import 'main_shell_page.dart';
import 'theme.dart';

/// ReadFlow 应用根组件：接入冷启动鉴权恢复、全局前后台会话埋点、断网恢复补报与主导航路由切换。
class ReadFlowApp extends ConsumerStatefulWidget {
  const ReadFlowApp({
    super.key,
    this.themeMode = ReadFlowThemeMode.light,
    this.enableDesktopWebFrame = kIsWeb,
  });

  final ReadFlowThemeMode themeMode;
  final bool enableDesktopWebFrame;

  @override
  ConsumerState<ReadFlowApp> createState() => _ReadFlowAppState();
}

class _ReadFlowAppState extends ConsumerState<ReadFlowApp> {
  late final AppLifecycleListener _lifecycleListener;
  bool _coldOpenTracked = false;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onPause: _handleEnterBackground,
      onHide: _handleEnterBackground,
      onResume: _handleReturnForeground,
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  Future<void> _trackColdOpen({required bool isLoggedIn}) async {
    if (_coldOpenTracked) {
      return;
    }
    _coldOpenTracked = true;
    final sessionManager = ref.read(sessionManagerProvider);
    final analytics = ref.read(analyticsServiceProvider);
    await sessionManager.startColdSession();
    await analytics.track(AnalyticsEventNames.appOpen, <String, Object?>{
      'launch_type': 'cold',
      'is_logged_in': isLoggedIn,
    });
    if (!ref.read(connectivityProvider)) {
      await analytics.flushNow();
    }
  }

  void _handleEnterBackground() {
    final sessionManager = ref.read(sessionManagerProvider);
    final analytics = ref.read(analyticsServiceProvider);
    unawaited(sessionManager.onEnterBackground());
    if (!ref.read(connectivityProvider)) {
      unawaited(analytics.flushNow());
    }
  }

  void _handleReturnForeground() {
    unawaited(_resumeSessionIfNeeded());
  }

  Future<void> _resumeSessionIfNeeded() async {
    final sessionManager = ref.read(sessionManagerProvider);
    final result = await sessionManager.onReturnForeground();
    if (!mounted) {
      return;
    }
    final analytics = ref.read(analyticsServiceProvider);
    if (result.didSplit) {
      final isLoggedIn =
          ref.read(authControllerProvider).status == AuthStatus.authenticated;
      await analytics.track(AnalyticsEventNames.appOpen, <String, Object?>{
        'launch_type': 'warm',
        'is_logged_in': isLoggedIn,
      });
    }
    if (!ref.read(connectivityProvider)) {
      await analytics.flushNow();
    }
  }

  @override
  Widget build(BuildContext context) {
    // 鉴权冷启动完成后（SeedLoader 与 DB 已就绪），上报 app_open(cold) 并触发补报
    ref.listen<AuthState>(authControllerProvider, (
      AuthState? previous,
      AuthState next,
    ) {
      if (previous?.status == AuthStatus.initializing &&
          next.status != AuthStatus.initializing) {
        unawaited(
          _trackColdOpen(isLoggedIn: next.status == AuthStatus.authenticated),
        );
      }
    });

    // 全局网络从离线切回在线时自动触发一次埋点补报
    ref.listen<bool>(connectivityProvider, (bool? previous, bool next) {
      if (previous == true && next == false) {
        unawaited(ref.read(analyticsServiceProvider).flushNow());
      }
    });

    final authState = ref.watch(authControllerProvider);

    final Widget home = switch (authState.status) {
      AuthStatus.initializing => const _ReadFlowLoadingPage(),
      AuthStatus.unauthenticated => const LoginPage(),
      AuthStatus.authenticated => const MainShellPage(),
    };

    return MaterialApp(
      title: 'ReadFlow',
      debugShowCheckedModeBanner: false,
      theme: buildReadFlowTheme(widget.themeMode),
      builder: (BuildContext context, Widget? child) {
        if (child == null) {
          return const SizedBox.shrink();
        }
        return DesktopWebViewportFrame(
          enabled: widget.enableDesktopWebFrame,
          child: child,
        );
      },
      home: home,
    );
  }
}

class _ReadFlowLoadingPage extends StatelessWidget {
  const _ReadFlowLoadingPage();

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const ReadFlowBrandLogo(size: 64),
              const SizedBox(height: 16),
              Text(
                'ReadFlow',
                style: ReadFlowTypography.readerTitleStyle(
                  color: colors.inkPrimary,
                  fontSize: 28,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '英语精读 · 每天进步一点',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.inkSecondary),
              ),
              const SizedBox(height: 24),
              SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(
                  strokeWidth: 2.2,
                  color: colors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
