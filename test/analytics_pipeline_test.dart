import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/theme.dart';
import 'package:xdf_english_learning/core/analytics/analytics_models.dart';
import 'package:xdf_english_learning/core/analytics/analytics_providers.dart';
import 'package:xdf_english_learning/core/analytics/analytics_queries.dart';
import 'package:xdf_english_learning/core/analytics/analytics_service.dart';
import 'package:xdf_english_learning/core/analytics/impression_tracker.dart';
import 'package:xdf_english_learning/core/analytics/reading_timer.dart';
import 'package:xdf_english_learning/core/analytics/session_manager.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_repository.dart';
import 'package:xdf_english_learning/features/profile_debug/analytics_debug_page.dart';
import 'package:xdf_english_learning/features/profile_debug/profile_page.dart';

class _StubAuthController extends AuthController {
  _StubAuthController(this._session);

  final AuthSession _session;

  @override
  AuthState build() => AuthState.authenticated(_session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SessionManager 30s split rule', () {
    test('keeps same session within 30s background and splits into new session after >30s', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      var now = DateTime(2026, 12, 29, 10, 0, 0);
      final manager = SessionManager(clock: () => now);

      final coldSession = await manager.startColdSession();
      expect(coldSession, isNotEmpty);

      // 切后台 25 秒后回到前台 -> 延续原会话
      await manager.onEnterBackground();
      now = now.add(const Duration(seconds: 25));
      final sameResult = await manager.onReturnForeground();
      expect(sameResult.didSplit, isFalse);
      expect(sameResult.sessionId, coldSession);

      // 切后台 31 秒后回到前台 -> 切分新会话
      await manager.onEnterBackground();
      now = now.add(const Duration(seconds: 31));
      final splitResult = await manager.onReturnForeground();
      expect(splitResult.didSplit, isTrue);
      expect(splitResult.sessionId, isNot(coldSession));
    });
  });

  group('ReadingTimer <2s filter & 60s anti-AFK guard', () {
    test('filters accidental taps under 2s and pauses accumulation after 60s of inactivity', () {
      var now = DateTime(2026, 12, 29, 11, 0, 0);
      final timer = ReadingTimer(clock: () => now);

      // 1. 停留 1.5s -> 误触过滤返回 null
      timer.start(initialScrollDepth: 0.1);
      now = now.add(const Duration(milliseconds: 1500));
      expect(timer.settle(), isNull);

      // 2. 活跃后静置 120s（无触摸/滚动）-> 仅计入 60s 防挂机上限
      timer.start(initialScrollDepth: 0.2);
      now = now.add(const Duration(seconds: 120));
      final afkResult = timer.settle();
      expect(afkResult, isNotNull);
      expect(afkResult!.durationSec, 60);
      expect(afkResult.maxScrollDepth, closeTo(0.2, 0.001));

      // 3. 中途交互刷新窗口 + 切后台暂停不计入
      timer.start(initialScrollDepth: 0.3);
      now = now.add(const Duration(seconds: 40));
      timer.recordInteraction(scrollDepth: 0.68);
      now = now.add(const Duration(seconds: 25));
      timer.onForegroundChanged(false);
      now = now.add(const Duration(seconds: 50)); // 后台 50s 不计入
      timer.onForegroundChanged(true);
      now = now.add(const Duration(seconds: 10));
      final activeResult = timer.settle();
      expect(activeResult, isNotNull);
      expect(activeResult!.durationSec, 75); // 40 + 25 + 10
      expect(activeResult.maxScrollDepth, closeTo(0.68, 0.001));
    });
  });

  group('ImpressionTracker >=50% area & >=500ms dwell dedup', () {
    test('requires >=50% visibility for >=500ms and deduplicates within same session and filter', () async {
      final exposed = <ImpressionRecord>[];
      final tracker = ImpressionTracker(
        onExpose: exposed.add,
        minDwellDuration: const Duration(milliseconds: 60),
      );
      addTearDown(tracker.dispose);

      // 可见面积 40% < 50% -> 不触发
      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'all:all',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 0.40,
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(exposed, isEmpty);

      // 可见面积 80% 但停留不足即滑出 -> 取消计时不触发
      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'all:all',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 0.80,
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'all:all',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 0.20,
      );
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(exposed, isEmpty);

      // 可见面积 75% 且满足连续停留 -> 触发 1 次，同会话同筛选重复汇报去重
      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'all:all',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 0.75,
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(exposed.length, 1);

      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'all:all',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 1.0,
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(exposed.length, 1);

      // 切换筛选维度后允许重新计一次曝光
      tracker.updateVisibility(
        sessionId: 'sess_1',
        filterKey: 'tech:B1',
        articleId: 'art-01',
        position: 0,
        category: 'tech',
        difficulty: 'B1',
        visibleFraction: 0.90,
      );
      await Future<void>.delayed(const Duration(milliseconds: 90));
      expect(exposed.length, 2);
    });
  });

  group(
    'AnalyticsService backoff, retry failure, dedup & offline catch-up',
    () {
      test(
        'computes exponential backoff 5s/10s/20s/40s/80s capped at 300s',
        () {
          expect(
            AnalyticsService.computeBackoff(1),
            const Duration(seconds: 5),
          );
          expect(
            AnalyticsService.computeBackoff(2),
            const Duration(seconds: 10),
          );
          expect(
            AnalyticsService.computeBackoff(3),
            const Duration(seconds: 20),
          );
          expect(
            AnalyticsService.computeBackoff(4),
            const Duration(seconds: 40),
          );
          expect(
            AnalyticsService.computeBackoff(5),
            const Duration(seconds: 80),
          );
          expect(
            AnalyticsService.computeBackoff(6),
            const Duration(seconds: 160),
          );
          expect(
            AnalyticsService.computeBackoff(7),
            const Duration(seconds: 300),
          );
          expect(
            AnalyticsService.computeBackoff(10),
            const Duration(seconds: 300),
          );
        },
      );

      test('deduplicates by event_id, retries with exponential backoff up to 5 failures, and flushes offline queue when online', () async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        var now = DateTime(2026, 12, 29, 12, 0, 0);
        var offline = true;
        final sessionManager = SessionManager(clock: () => now);
        final endpoint = MockAnalyticsEndpoint();
        final service = AnalyticsService(
          db: db,
          sessionManager: sessionManager,
          endpoint: endpoint,
          isOffline: () => offline,
          currentUserId: () => SeedLoader.demoUserId,
          clock: () => now,
          enablePeriodicTimer: false,
        );
        addTearDown(service.dispose);

        await sessionManager.startColdSession();

        // 1. 离线写入 + event_id 幂等去重
        await service.track(
          AnalyticsEventNames.appOpen,
          const <String, Object?>{'launch_type': 'cold', 'is_logged_in': true},
          eventId: 'evt-fixed-001',
        );
        await service.track(
          AnalyticsEventNames.appOpen,
          const <String, Object?>{'launch_type': 'cold', 'is_logged_in': true},
          eventId: 'evt-fixed-001',
        );
        await service.track(
          AnalyticsEventNames.offlineHit,
          const <String, Object?>{'scene': 'list'},
          eventId: 'evt-fixed-002',
        );

        final allRows = await db.select(db.analyticsEvents).get();
        expect(allRows.length, 2);
        expect(allRows.every((e) => e.status == 'pending'), isTrue);
        expect(allRows.every((e) => e.isOffline == 1), isTrue);

        // 离线期间 flushNow 跳过并保留 pending
        final offlineReceipt = await service.flushNow();
        expect(offlineReceipt.skippedOffline, isTrue);
        expect(endpoint.receivedUniqueCount, 0);

        // 2. 切回在线 + 模拟上报接口连续失败 5 次 -> 验证指数退避与最终标 failed
        offline = false;
        service.setSimulateFailure(true);

        final expectedBackoffSeconds = <int>[5, 10, 20, 40];
        for (var attempt = 1; attempt <= 4; attempt++) {
          final failReceipt = await service.flushNow();
          expect(failReceipt.succeeded, isFalse);
          expect(failReceipt.batchSize, 2);

          final row = await (db.select(
            db.analyticsEvents,
          )..where((tbl) => tbl.eventId.equals('evt-fixed-001'))).getSingle();
          expect(row.status, 'pending');
          expect(row.retryCount, attempt);
          expect(
            row.nextRetryAt - now.millisecondsSinceEpoch,
            expectedBackoffSeconds[attempt - 1] * 1000,
          );

          // 未到退避窗口时不会提前发送
          now = now.add(
            Duration(seconds: expectedBackoffSeconds[attempt - 1] - 1),
          );
          final earlySkip = await service.flushNow();
          expect(earlySkip.batchSize, 0);

          // 到达退避时间
          now = now.add(const Duration(seconds: 1));
        }

        // 第 5 次失败 -> 标记 failed
        final fifthFail = await service.flushNow();
        expect(fifthFail.succeeded, isFalse);
        final failedRow = await (db.select(
          db.analyticsEvents,
        )..where((tbl) => tbl.eventId.equals('evt-fixed-001'))).getSingle();
        expect(failedRow.status, 'failed');
        expect(failedRow.retryCount, 5);
        expect(failedRow.lastError, isNotNull);

        // 3. 恢复接口正常，新写入事件在线批量上报成功标记 sent
        service.setSimulateFailure(false);
        await service.track(
          AnalyticsEventNames.articleShare,
          const <String, Object?>{
            'article_id': 'art-01',
            'channel': 'clipboard',
            'is_offline': false,
          },
          eventId: 'evt-fixed-003',
        );
        final okReceipt = await service.flushNow();
        expect(okReceipt.succeeded, isTrue);
        expect(okReceipt.batchSize, 1);
        expect(endpoint.hasReceived('evt-fixed-003'), isTrue);

        final sentRow = await (db.select(
          db.analyticsEvents,
        )..where((tbl) => tbl.eventId.equals('evt-fixed-003'))).getSingle();
        expect(sentRow.status, 'sent');
      });
    },
  );

  group('AnalyticsQueries 3 real SQLite analytical queries', () {
    test('computes accurate 7-day distribution, 4-stage funnel, and difficulty stats from SQLite', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await SeedLoader.ensureSeeded(db);

      final today = DateTime(2026, 12, 29, 15, 0, 0);
      final twoDaysAgo = today.subtract(const Duration(days: 2));
      final tenDaysAgo = today.subtract(const Duration(days: 10));

      final sessionManager = SessionManager(clock: () => today);
      final service = AnalyticsService(
        db: db,
        sessionManager: sessionManager,
        endpoint: MockAnalyticsEndpoint(),
        isOffline: () => true,
        currentUserId: () => SeedLoader.demoUserId,
        clock: () => today,
        enablePeriodicTimer: false,
      );
      addTearDown(service.dispose);
      await sessionManager.startColdSession();

      // 种子文章难度：art-01 (B1), art-02 (B2), art-03 (A2), art-04 (C1)
      // 曝光 4 篇 -> 打开 3 篇 -> 阅读过半 2 篇 -> 完成 1 篇
      for (var i = 0; i < 4; i++) {
        final id = 'art-0${i + 1}';
        await service.track(
          AnalyticsEventNames.articleListExpose,
          <String, Object?>{
            'article_id': id,
            'position': i,
            'category': 'tech',
          },
          timestampMs: today.millisecondsSinceEpoch,
        );
      }

      for (final id in <String>['art-01', 'art-02', 'art-03']) {
        await service.track(AnalyticsEventNames.articleOpen, <String, Object?>{
          'article_id': id,
          'category': 'tech',
          'difficulty': id == 'art-01' ? 'B1' : (id == 'art-02' ? 'B2' : 'A2'),
          'source': 'list',
        }, timestampMs: today.millisecondsSinceEpoch);
      }

      // 近 7 日阅读时长分布：today 两笔（120s + 60s = 180s），twoDaysAgo 一笔（90s），tenDaysAgo 一笔（不计入 7 日）
      await service.track(
        AnalyticsEventNames.readDuration,
        const <String, Object?>{
          'article_id': 'art-01',
          'duration_sec': 120,
          'scroll_depth': 0.85,
          'is_completed': true,
        },
        timestampMs: today.millisecondsSinceEpoch,
      );
      await service.track(
        AnalyticsEventNames.readDuration,
        const <String, Object?>{
          'article_id': 'art-02',
          'duration_sec': 60,
          'scroll_depth': 0.55,
          'is_completed': false,
        },
        timestampMs: today.millisecondsSinceEpoch + 1000,
      );
      await service.track(
        AnalyticsEventNames.readDuration,
        const <String, Object?>{
          'article_id': 'art-03',
          'duration_sec': 90,
          'scroll_depth': 0.30, // < 0.5 不计入阅读过半
          'is_completed': false,
        },
        timestampMs: twoDaysAgo.millisecondsSinceEpoch,
      );
      await service.track(
        AnalyticsEventNames.readDuration,
        const <String, Object?>{
          'article_id': 'art-04',
          'duration_sec': 300,
          'scroll_depth': 0.40,
          'is_completed': false,
        },
        timestampMs: tenDaysAgo.millisecondsSinceEpoch,
      );

      // 完读 art-01 (B1)
      await service.track(
        AnalyticsEventNames.articleFinish,
        const <String, Object?>{
          'article_id': 'art-01',
          'total_read_sec': 120,
          'difficulty': 'B1',
        },
        timestampMs: today.millisecondsSinceEpoch + 2000,
      );

      // 在 art-01 (B1) 收藏 2 个词（add）、移除 1 个词（remove，不计入 add 密度）
      await service.track(
        AnalyticsEventNames.wordCollect,
        const <String, Object?>{
          'article_id': 'art-01',
          'word': 'resilient',
          'action': 'add',
        },
        timestampMs: today.millisecondsSinceEpoch + 3000,
      );
      await service.track(
        AnalyticsEventNames.wordCollect,
        const <String, Object?>{
          'article_id': 'art-01',
          'word': 'acoustic',
          'action': 'add',
        },
        timestampMs: today.millisecondsSinceEpoch + 4000,
      );
      await service.track(
        AnalyticsEventNames.wordCollect,
        const <String, Object?>{
          'article_id': 'art-01',
          'word': 'acoustic',
          'action': 'remove',
        },
        timestampMs: today.millisecondsSinceEpoch + 5000,
      );

      final queries = AnalyticsQueries(db: db, clock: () => today);

      // SQL 1：近 7 日分布
      final last7 = await queries.queryLast7DaysReading();
      expect(last7.length, 7);
      expect(last7.last.totalSeconds, 180);
      expect(last7.last.readCount, 2);
      expect(last7.last.distinctArticles, 2);
      expect(last7[4].totalSeconds, 90);
      expect(last7[4].distinctArticles, 1);

      // SQL 2：阅读转化漏斗
      final funnel = await queries.queryReadingFunnel();
      expect(funnel.map((e) => e.count).toList(), <int>[4, 3, 2, 1]);
      expect(funnel[0].conversionRate, closeTo(1.0, 0.001));
      expect(funnel[1].conversionRate, closeTo(0.75, 0.001));
      expect(funnel[2].conversionRate, closeTo(0.50, 0.001));
      expect(funnel[3].conversionRate, closeTo(0.25, 0.001));

      // SQL 3：分难度完读率与生词收藏密度
      final diffStats = await queries.queryDifficultyStats();
      expect(diffStats.map((e) => e.difficulty).toList(), <String>[
        'A2',
        'B1',
        'B2',
        'C1',
      ]);
      final b1 = diffStats.firstWhere((e) => e.difficulty == 'B1');
      expect(b1.openedArticles, 1);
      expect(b1.finishedArticles, 1);
      expect(b1.completionRate, closeTo(1.0, 0.001));
      expect(b1.avgReadSeconds, closeTo(120.0, 0.01));
      expect(b1.totalVocabCount, 2);
      expect(b1.avgVocabPerArticle, closeTo(2.0, 0.01));
    });
  });

  group('ProfilePage & AnalyticsDebugPage UI smoke', () {
    testWidgets(
      'renders ProfilePage without offline-ready badge and navigates to AnalyticsDebugPage with all 3 SQL cards',
      (WidgetTester tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        await tester.runAsync(() => SeedLoader.ensureSeeded(db));

        final demoUser = await tester.runAsync(
          () =>
              (db.select(
                    db.users,
                  )..where((Users tbl) => tbl.id.equals(SeedLoader.demoUserId)))
                  .getSingle(),
        );
        final tokenService = MockTokenService();
        final session = AuthSession(
          user: demoUser!,
          token: tokenService.issueToken(
            userId: demoUser.id,
            email: demoUser.email,
          ),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              authControllerProvider.overrideWith(
                () => _StubAuthController(session),
              ),
              remoteDataSourceProvider.overrideWith(
                (Ref ref) => MockRemoteDataSource(
                  tokenService: tokenService,
                  isOffline: () => ref.read(connectivityProvider),
                  latency: Duration.zero,
                ),
              ),
              analyticsServiceProvider.overrideWith((Ref ref) {
                final svc = AnalyticsService(
                  db: db,
                  sessionManager: ref.watch(sessionManagerProvider),
                  endpoint: ref.watch(mockAnalyticsEndpointProvider),
                  isOffline: () => ref.read(connectivityProvider),
                  currentUserId: () => demoUser.id,
                  enablePeriodicTimer: false,
                );
                ref.onDispose(svc.dispose);
                return svc;
              }),
            ],
            child: MaterialApp(
              theme: buildReadFlowTheme(ReadFlowThemeMode.light),
              home: const ProfilePage(),
            ),
          ),
        );

        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        expect(find.text('我的'), findsOneWidget);
        expect(find.text('Demo Reader'), findsOneWidget);
        expect(find.textContaining('离线就绪'), findsNothing);
        expect(
          find.byKey(const Key('profile_sync_now_button')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('profile_analytics_debug_row')),
          findsOneWidget,
        );

        // 点击进入埋点调试与数据分析看板
        await tester.tap(find.byKey(const Key('profile_analytics_debug_row')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();

        final debugScrollable = find.descendant(
          of: find.byType(AnalyticsDebugPage),
          matching: find.byType(Scrollable),
        );

        expect(find.byType(AnalyticsDebugPage), findsOneWidget);
        expect(
          find.byKey(const Key('debug_last_receipt_banner')),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_chart_7days_card')),
          200,
          scrollable: debugScrollable,
        );
        expect(find.byKey(const Key('sql_chart_7days_card')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_funnel_card')),
          200,
          scrollable: debugScrollable,
        );
        expect(find.byKey(const Key('sql_funnel_card')), findsOneWidget);

        await tester.scrollUntilVisible(
          find.byKey(const Key('sql_difficulty_card')),
          200,
          scrollable: debugScrollable,
        );
        expect(find.byKey(const Key('sql_difficulty_card')), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(db.close);
      },
    );
  });
}
