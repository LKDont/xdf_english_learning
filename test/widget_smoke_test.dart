import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/app.dart';
import 'package:xdf_english_learning/app/main_shell_page.dart';
import 'package:xdf_english_learning/core/analytics/analytics_models.dart';
import 'package:xdf_english_learning/core/analytics/analytics_providers.dart';
import 'package:xdf_english_learning/core/analytics/analytics_service.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/profile_debug/analytics_debug_page.dart';
import 'package:xdf_english_learning/features/profile_debug/profile_page.dart';
import 'package:xdf_english_learning/features/reader/article_reader_page.dart';
import 'package:xdf_english_learning/features/reader/widgets/completion_celebration_dialog.dart';
import 'package:xdf_english_learning/features/vocabulary/vocabulary_list_page.dart';

class _FakeSystemConnectivityMonitor implements SystemConnectivityMonitor {
  _FakeSystemConnectivityMonitor({
    List<ConnectivityResult> initialResults = const <ConnectivityResult>[
      ConnectivityResult.wifi,
    ],
    this.throwMissingPlugin = false,
  }) : _current = initialResults;

  final StreamController<List<ConnectivityResult>> _controller =
      StreamController<List<ConnectivityResult>>.broadcast();
  List<ConnectivityResult> _current;
  final bool throwMissingPlugin;

  void emit(List<ConnectivityResult> results) {
    _current = results;
    if (!_controller.isClosed) {
      _controller.add(results);
    }
  }

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async {
    if (throwMissingPlugin) {
      throw MissingPluginException('No connectivity_plus implementation');
    }
    return _current;
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged {
    if (throwMissingPlugin) {
      throw MissingPluginException('No connectivity_plus stream');
    }
    return _controller.stream;
  }

  Future<void> dispose() => _controller.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NetworkStatusState & system connectivity monitoring', () {
    test(
      'evaluates all four systemOffline || simulatedOffline combinations',
      () {
        const bothOnline = NetworkStatusState(
          systemOffline: false,
          simulatedOffline: false,
        );
        const systemOnly = NetworkStatusState(
          systemOffline: true,
          simulatedOffline: false,
        );
        const simulatedOnly = NetworkStatusState(
          systemOffline: false,
          simulatedOffline: true,
        );
        const bothOffline = NetworkStatusState(
          systemOffline: true,
          simulatedOffline: true,
        );

        expect(bothOnline.isOffline, isFalse);
        expect(systemOnly.isOffline, isTrue);
        expect(simulatedOnly.isOffline, isTrue);
        expect(bothOffline.isOffline, isTrue);

        // 验证 connectivity_plus 结果解析规则
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[],
          ),
          isTrue,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.none],
          ),
          isTrue,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.wifi],
          ),
          isFalse,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.mobile],
          ),
          isFalse,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.ethernet],
          ),
          isFalse,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.vpn],
          ),
          isFalse,
        );
        expect(
          SystemConnectivityMonitor.isSystemOfflineFromResults(
            const <ConnectivityResult>[ConnectivityResult.other],
          ),
          isFalse,
        );
      },
    );

    test('syncs connectivityProvider with system stream changes, manual switch, and MissingPluginException fallback', () async {
      final fakeMonitor = _FakeSystemConnectivityMonitor();
      addTearDown(fakeMonitor.dispose);

      final container = ProviderContainer(
        overrides: [
          systemConnectivityMonitorProvider.overrideWithValue(fakeMonitor),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(connectivityProvider), isFalse);
      await Future<void>.delayed(Duration.zero);

      // 1. 系统断网（如打开飞行模式）
      fakeMonitor.emit(const <ConnectivityResult>[ConnectivityResult.none]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(networkStatusProvider).systemOffline, isTrue);
      expect(container.read(networkStatusProvider).simulatedOffline, isFalse);
      expect(container.read(connectivityProvider), isTrue);

      // 2. 同时打开模拟断网，随后系统恢复 Wi-Fi -> 仍保持离线（模拟开关兜底）
      container.read(networkStatusProvider.notifier).setSimulatedOffline(true);
      fakeMonitor.emit(const <ConnectivityResult>[ConnectivityResult.wifi]);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(networkStatusProvider).systemOffline, isFalse);
      expect(container.read(networkStatusProvider).simulatedOffline, isTrue);
      expect(container.read(connectivityProvider), isTrue);

      // 3. 关闭模拟断网 -> 恢复综合在线
      container.read(networkStatusProvider.notifier).setSimulatedOffline(false);
      expect(container.read(connectivityProvider), isFalse);

      // 4. MissingPluginException 场景优雅回退为在线不抛异常
      final missingMonitor = _FakeSystemConnectivityMonitor(
        throwMissingPlugin: true,
      );
      addTearDown(missingMonitor.dispose);
      final fallbackContainer = ProviderContainer(
        overrides: [
          systemConnectivityMonitorProvider.overrideWithValue(missingMonitor),
        ],
      );
      addTearDown(fallbackContainer.dispose);
      expect(fallbackContainer.read(connectivityProvider), isFalse);
      await Future<void>.delayed(Duration.zero);
      expect(
        fallbackContainer.read(networkStatusProvider).systemOffline,
        isFalse,
      );
    });
  });

  group('ReadFlow E2E Offline-First Smoke Test', () {
    testWidgets(
      'completes login, system airplane-mode offline reading, completion celebration, SQL dashboard, and auto-flush on reconnect',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        final fakeMonitor = _FakeSystemConnectivityMonitor();
        final endpoint = MockAnalyticsEndpoint();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              systemConnectivityMonitorProvider.overrideWithValue(fakeMonitor),
              mockAnalyticsEndpointProvider.overrideWithValue(endpoint),
              remoteDataSourceProvider.overrideWith((Ref ref) {
                return MockRemoteDataSource(
                  tokenService: ref.watch(mockTokenServiceProvider),
                  isOffline: () => ref.read(connectivityProvider),
                  latency: Duration.zero,
                );
              }),
              analyticsServiceProvider.overrideWith((Ref ref) {
                final svc = AnalyticsService(
                  db: db,
                  sessionManager: ref.watch(sessionManagerProvider),
                  endpoint: endpoint,
                  isOffline: () => ref.read(connectivityProvider),
                  currentUserId: () =>
                      ref.read(authControllerProvider).session?.user.id ?? '',
                  enablePeriodicTimer: false,
                );
                ref.onDispose(svc.dispose);
                return svc;
              }),
            ],
            child: const ReadFlowApp(),
          ),
        );

        // 等待冷启动种子导入与鉴权初始化完成进入登录页
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 180)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('login_email_field')), findsOneWidget);

        // 1. 错误密码校验拦截
        await tester.enterText(
          find.byKey(const Key('login_email_field')),
          SeedLoader.demoUserEmail,
        );
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          'WrongPass999',
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        expect(find.text('邮箱或密码错误'), findsOneWidget);
        expect(find.byType(MainShellPage), findsNothing);

        // 2. 演示账号正确登录进入 MainShellPage
        await tester.enterText(
          find.byKey(const Key('login_password_field')),
          SeedLoader.demoUserPassword,
        );
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 160)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.byType(MainShellPage), findsOneWidget);
        expect(find.text('发现阅读'), findsOneWidget);

        // 3. 切至「我的」Tab，断言不再渲染「模拟断网 / 飞行模式」开关
        await tester.tap(find.text('我的'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        expect(find.byType(ProfilePage), findsOneWidget);
        expect(find.byKey(const Key('profile_offline_switch')), findsNothing);
        expect(find.text('模拟断网 / 飞行模式'), findsNothing);

        // 4. 模拟手机开启真实系统飞行模式（系统网络回调 ConnectivityResult.none）
        fakeMonitor.emit(const <ConnectivityResult>[ConnectivityResult.none]);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 40)),
        );
        await tester.pump();

        // 切回「阅读」Tab：验证预缓存标签与未缓存文章离线友好提示
        await tester.tap(find.text('阅读'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byKey(const Key('cached_badge_art-01')), findsOneWidget);

        final listScroll = find.descendant(
          of: find.byKey(const Key('article_list_view')),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('article_card_art-04')),
          260,
          scrollable: listScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('article_card_art-04')),
        );
        await tester.pump();
        expect(find.byKey(const Key('cached_badge_art-04')), findsNothing);

        // 点击未缓存文章 art-04 -> 展示离线友好提示卡片不白屏
        await tester.tap(find.byKey(const Key('article_card_art-04')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 380));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        expect(find.byType(ArticleReaderPage), findsOneWidget);
        expect(
          find.byKey(const Key('reader_offline_uncached_card')),
          findsOneWidget,
        );

        await tester.ensureVisible(
          find.byKey(const Key('reader_offline_back_button')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('reader_offline_back_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 360));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        // 5. 滚回顶部打开预缓存文章 art-01 -> 离线命中缓存、记录 offline_hit、点击阅读完成弹出三段庆祝
        await tester.scrollUntilVisible(
          find.byKey(const Key('article_card_art-01')),
          -260,
          scrollable: listScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('article_card_art-01')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('article_card_art-01')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 380));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(ArticleReaderPage), findsOneWidget);
        expect(find.byKey(const Key('reader_scroll_view')), findsOneWidget);

        // 校验本地 SQLite 已写入 offline_hit(scene: 'detail', article_id: 'art-01')
        final offlineHits = await tester.runAsync(
          () =>
              (db.select(db.analyticsEvents)..where(
                    (AnalyticsEvents tbl) =>
                        tbl.eventName.equals(AnalyticsEventNames.offlineHit),
                  ))
                  .get(),
        );
        expect(
          offlineHits!.any(
            (AnalyticsEventRecord e) =>
                e.payloadJson.contains('"scene":"detail"') &&
                e.payloadJson.contains('"article_id":"art-01"'),
          ),
          isTrue,
        );

        // 滚动至文末点击「阅读完成」触发三段式自绘庆祝弹窗
        final readerScroll = find.descendant(
          of: find.byKey(const Key('reader_scroll_view')),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('reader_complete_button')),
          300,
          scrollable: readerScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('reader_complete_button')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('reader_complete_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 600));

        expect(find.byType(CompletionCelebrationDialog), findsOneWidget);
        expect(
          find.byKey(const Key('celebration_checkmark_paint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('celebration_confetti_paint')),
          findsOneWidget,
        );

        // 点击「完成并返回」回到主壳
        await tester.tap(
          find.byKey(const Key('celebration_finish_back_button')),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        expect(find.byType(ArticleReaderPage), findsNothing);

        // 6. 切至「生词本」Tab 验证渲染正常
        await tester.tap(find.text('生词本'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        expect(find.byType(VocabularyListPage), findsOneWidget);

        // 7. 切至「我的」Tab：验证「已精读」更新为 1 篇，进入埋点调试页验证「系统离线」状态与 3 项 SQL 看板
        await tester.tap(find.text('我的'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        final profileScroll = find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_overview_card')),
          -200,
          scrollable: profileScroll,
        );
        expect(find.text('1 篇'), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_analytics_debug_row')),
          200,
          scrollable: profileScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('profile_analytics_debug_row')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('profile_analytics_debug_row')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();

        expect(find.byType(AnalyticsDebugPage), findsOneWidget);
        expect(find.text('系统离线'), findsOneWidget);
        expect(find.text('当前设备系统已断网'), findsOneWidget);
        final debugSwitch = tester.widget<Switch>(
          find.byKey(const Key('debug_offline_switch')),
        );
        expect(debugSwitch.value, isFalse);
        expect(
          find.byKey(const Key('debug_last_receipt_banner')),
          findsOneWidget,
        );

        final debugScroll = find.descendant(
          of: find.byType(AnalyticsDebugPage),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_chart_7days_card')),
          220,
          scrollable: debugScroll,
        );
        expect(find.byKey(const Key('sql_chart_7days_card')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_funnel_card')),
          220,
          scrollable: debugScroll,
        );
        expect(find.byKey(const Key('sql_funnel_card')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_difficulty_card')),
          220,
          scrollable: debugScroll,
        );
        expect(find.byKey(const Key('sql_difficulty_card')), findsOneWidget);

        // 8. 模拟关闭系统飞行模式恢复 Wi-Fi -> 自动切换为「在线」并自动触发埋点补报
        fakeMonitor.emit(const <ConnectivityResult>[ConnectivityResult.wifi]);
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 140)),
        );
        await tester.pump();

        expect(find.text('在线'), findsOneWidget);
        expect(find.text('当前设备系统已断网'), findsNothing);
        expect(endpoint.receivedUniqueCount, greaterThan(0));
        final remainingPending = await tester.runAsync(
          () =>
              (db.select(db.analyticsEvents)..where(
                    (AnalyticsEvents tbl) => tbl.status.equals('pending'),
                  ))
                  .get(),
        );
        expect(remainingPending, isEmpty);

        // 9. 开启调试页「模拟断网」开关 -> 顶部胶囊切换为「模拟离线」
        await tester.scrollUntilVisible(
          find.byKey(const Key('debug_offline_switch')),
          -220,
          scrollable: debugScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('debug_offline_switch')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('debug_offline_switch')));
        await tester.pump();
        expect(find.text('模拟离线'), findsOneWidget);

        // 安全卸载所有 Drift 流并释放内存库与模拟流
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(() async {
          await fakeMonitor.dispose();
          await db.close();
        });
      },
    );
  });
}
