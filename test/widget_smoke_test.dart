import 'package:drift/native.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('ReadFlow E2E Offline-First Smoke Test', () {
    testWidgets(
      'completes login validation, airplane-mode offline reading, completion celebration, and SQL analytics verification',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        tester.view.physicalSize = const Size(430, 932);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final db = AppDatabase.forTesting(NativeDatabase.memory());

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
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
                  endpoint: ref.watch(mockAnalyticsEndpointProvider),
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

        // 3. 切至「我的」Tab 并开启「模拟断网 / 飞行模式」
        await tester.tap(find.text('我的'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        expect(find.byType(ProfilePage), findsOneWidget);
        final profileScroll = find.descendant(
          of: find.byType(ProfilePage),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('profile_offline_switch')),
          200,
          scrollable: profileScroll,
        );
        await tester.ensureVisible(
          find.byKey(const Key('profile_offline_switch')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('profile_offline_switch')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // 4. 切回「阅读」Tab：验证预缓存标签与未缓存文章离线友好提示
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

        // 7. 切至「我的」Tab：验证「已精读」已实时更新为 1 篇，并进入埋点调试与 3 项 SQL 看板
        await tester.tap(find.text('我的'));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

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
        expect(find.text('离线'), findsOneWidget);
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

        // 安全卸载所有 Drift 流并释放内存库
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(db.close);
      },
    );
  });
}
