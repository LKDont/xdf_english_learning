import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/theme.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/features/articles/article_list_page.dart';
import 'package:xdf_english_learning/features/articles/article_models.dart';
import 'package:xdf_english_learning/features/articles/article_providers.dart';
import 'package:xdf_english_learning/features/articles/article_repository.dart';
import 'package:xdf_english_learning/features/articles/article_search_page.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_repository.dart';
import 'package:xdf_english_learning/features/auth/login_page.dart';
import 'package:xdf_english_learning/features/auth/register_page.dart';

class _StubAuthenticatedController extends AuthController {
  _StubAuthenticatedController(this._session);

  final AuthSession _session;

  @override
  AuthState build() => AuthState.authenticated(_session);
}

class _StubUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Login & Register form validation and forbidden copy check', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    testWidgets(
      'validates login & register forms and omits forbidden technical copy',
      (WidgetTester tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                _StubUnauthenticatedController.new,
              ),
            ],
            child: MaterialApp(
              theme: buildReadFlowTheme(ReadFlowThemeMode.light),
              home: const LoginPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 验证登录页无技术/测试红线文案
        expect(find.textContaining('演示账号'), findsNothing);
        expect(find.textContaining('离线'), findsNothing);
        expect(find.textContaining('Mock'), findsNothing);
        expect(find.textContaining('本地加密'), findsNothing);

        // 空提交触发校验错误（hintText 与 errorText 同文案，共出现 2 次）
        await tester.tap(find.byKey(const Key('login_submit_button')));
        await tester.pump();
        expect(find.text('请输入邮箱账号'), findsNWidgets(2));
        expect(find.text('请输入密码'), findsNWidgets(2));

        // 跳转注册页并验证表单校验与纯净文案
        await tester.tap(find.byKey(const Key('goto_register_button')));
        await tester.pumpAndSettle();
        expect(find.byType(RegisterPage), findsOneWidget);
        expect(find.text('创建 ReadFlow 账号'), findsOneWidget);
        expect(find.textContaining('演示账号'), findsNothing);
        expect(find.textContaining('离线'), findsNothing);
        expect(find.textContaining('本地加密'), findsNothing);

        await tester.enterText(
          find.byKey(const Key('register_nickname_field')),
          'Alex',
        );
        await tester.enterText(
          find.byKey(const Key('register_email_field')),
          'bad-email',
        );
        await tester.enterText(
          find.byKey(const Key('register_password_field')),
          '123',
        );
        await tester.enterText(
          find.byKey(const Key('register_confirm_password_field')),
          '456',
        );
        await tester.tap(find.byKey(const Key('register_submit_button')));
        await tester.pump();

        expect(find.text('请输入有效的邮箱格式'), findsOneWidget);
        expect(find.text('密码长度至少为 6 位'), findsOneWidget);
        expect(find.text('两次输入的密码不一致'), findsOneWidget);
      },
    );
  });

  group(
    'Article pagination, filters, cached badge, full-text search & history',
    () {
      setUp(() {
        SharedPreferences.setMockInitialValues(<String, Object>{});
      });

      test('paginates 6 items per page, filters by category/difficulty, and verifies 8 cached badges', () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await SeedLoader.ensureSeeded(db);

        final tokenService = MockTokenService();
        final token = tokenService.issueToken(
          userId: SeedLoader.demoUserId,
          email: SeedLoader.demoUserEmail,
        );
        var offline = false;
        final remote = MockRemoteDataSource(
          tokenService: tokenService,
          isOffline: () => offline,
          latency: Duration.zero,
        );
        final repo = ArticleRepository(db: db, remote: remote);

        // 在线模式：通过 RemoteDataSource.fetchArticlePage 拉取第 1 页 6 条（总数 16 条）
        final page0 = await repo.fetchPage(
          userId: SeedLoader.demoUserId,
          token: token,
          isOffline: false,
          page: 0,
          pageSize: 6,
        );
        expect(page0.items, hasLength(6));
        expect(page0.hasMore, isTrue);
        expect(page0.totalCount, 16);

        // 离线模式：无缝降级查询本地 SQLite 第 2 页 6 条
        offline = true;
        final page1 = await repo.fetchPage(
          userId: SeedLoader.demoUserId,
          token: token,
          isOffline: true,
          page: 1,
          pageSize: 6,
        );
        expect(page1.items, hasLength(6));
        expect(page1.hasMore, isTrue);
        expect(page1.totalCount, 16);
        offline = false;

        // 第 3 页 4 条（总计 16 条）
        final page2 = await repo.fetchPage(
          userId: SeedLoader.demoUserId,
          token: token,
          isOffline: false,
          page: 2,
          pageSize: 6,
        );
        expect(page2.items, hasLength(4));
        expect(page2.hasMore, isFalse);
        expect(page2.totalCount, 16);

        final all = <ArticleWithProgress>[
          ...page0.items,
          ...page1.items,
          ...page2.items,
        ];
        expect(all.where((item) => item.isCached), hasLength(8));
        expect(all.where((item) => !item.isCached), hasLength(8));

        // 分类 + 难度联合筛选
        final techOnly = await repo.fetchPage(
          userId: SeedLoader.demoUserId,
          category: ArticleCategoryOption.tech,
          page: 0,
          pageSize: 6,
        );
        expect(techOnly.items, hasLength(4));
        expect(techOnly.hasMore, isFalse);
        expect(techOnly.totalCount, 4);

        final techB1 = await repo.fetchPage(
          userId: SeedLoader.demoUserId,
          category: ArticleCategoryOption.tech,
          difficulty: 'B1',
          page: 0,
          pageSize: 6,
        );
        expect(techB1.items, hasLength(1));
        expect(techB1.totalCount, 1);
        expect(
          techB1.items.single.article.title,
          'How Quiet Cities Redesign Urban Soundscapes',
        );
      });

      test('searches title/summary/cached content, builds highlight spans, and persists 10 history entries', () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        await SeedLoader.ensureSeeded(db);

        final tokenService = MockTokenService();
        final remote = MockRemoteDataSource(
          tokenService: tokenService,
          isOffline: () => false,
          latency: Duration.zero,
        );
        final repo = ArticleRepository(db: db, remote: remote);

        // 标题/摘要搜索（不区分大小写）
        final titleMatches = await repo.searchArticles(
          userId: SeedLoader.demoUserId,
          query: 'soundscapes',
        );
        expect(titleMatches, hasLength(1));
        expect(titleMatches.single.item.id, 'art-01');

        // 仅存在于已缓存正文中的词搜索（如 art-01 正文中的 "Zurich"）
        final bodyMatches = await repo.searchArticles(
          userId: SeedLoader.demoUserId,
          query: 'Zurich',
        );
        expect(bodyMatches, hasLength(1));
        expect(bodyMatches.single.item.id, 'art-01');
        expect(bodyMatches.single.matchedInContent, isTrue);
        expect(bodyMatches.single.snippet.toLowerCase(), contains('zurich'));

        // 关键词高亮 Span 生成
        final spans = buildHighlightedTextSpans(
          text: 'How Quiet Cities Redesign Urban Soundscapes',
          query: 'quiet',
          baseStyle: const TextStyle(color: Color(0xFF1A202C)),
          highlightBg: ReadFlowColors.light.highlightBg,
        );
        expect(spans, hasLength(3));
        expect(spans[1].text, 'Quiet');
        expect(spans[1].style?.backgroundColor, const Color(0xFFFDE4CE));

        // 最近 10 条搜索历史去重、置顶、上限截断、单删与清空
        for (var i = 1; i <= 12; i++) {
          await repo.addSearchHistory('term$i');
        }
        var history = await repo.loadSearchHistory();
        expect(history, hasLength(10));
        expect(history.first, 'term12');
        expect(history.last, 'term3');

        // 重复搜索旧词应置顶而不增加总数
        history = await repo.addSearchHistory('TERM5');
        expect(history, hasLength(10));
        expect(history.first, 'TERM5');

        // 单条删除
        history = await repo.removeSearchHistory('TERM5');
        expect(history, hasLength(9));
        expect(history, isNot(contains('TERM5')));

        // 一键清空
        await repo.clearSearchHistory();
        expect(await repo.loadSearchHistory(), isEmpty);
      });

      testWidgets(
        'renders ArticleListPage with filters, cached badges, and ArticleSearchPage UI',
        (WidgetTester tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          await tester.runAsync(() => SeedLoader.ensureSeeded(db));

          final demoUser = await tester.runAsync(
            () =>
                (db.select(db.users)
                      ..where((u) => u.email.equals(SeedLoader.demoUserEmail)))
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
                articleSkeletonDelayProvider.overrideWithValue(Duration.zero),
                articleLoadMoreDelayProvider.overrideWithValue(Duration.zero),
                authControllerProvider.overrideWith(
                  () => _StubAuthenticatedController(session),
                ),
                remoteDataSourceProvider.overrideWith((Ref ref) {
                  return MockRemoteDataSource(
                    tokenService: tokenService,
                    isOffline: () => ref.read(connectivityProvider),
                    latency: Duration.zero,
                  );
                }),
              ],
              child: MaterialApp(
                theme: buildReadFlowTheme(ReadFlowThemeMode.light),
                home: const ArticleListPage(),
              ),
            ),
          );
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          // 首页顶部栏无右上角离线徽章，展示发现阅读与搜索入口
          expect(find.text('发现阅读'), findsOneWidget);
          expect(find.text('已离线缓存'), findsNothing);
          expect(find.byKey(const Key('open_search_button')), findsOneWidget);

          // 首屏第一篇 art-01 为预缓存文章，应显示“已缓存”标签
          expect(
            find.text('How Quiet Cities Redesign Urban Soundscapes'),
            findsOneWidget,
          );
          expect(find.byKey(const Key('cached_badge_art-01')), findsOneWidget);

          // 切换分类至“商业”并筛选 B2，应精确展示 The Economics of Slow Craftsmanship
          await tester.tap(find.byKey(const Key('category_tab_business')));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(const Key('difficulty_chip_B2')));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          expect(
            find.text('The Economics of Slow Craftsmanship'),
            findsOneWidget,
          );
          expect(find.byKey(const Key('cached_badge_art-02')), findsOneWidget);

          // 打开搜索页并搜索关键词，验证命中与历史记录持久化 UI
          await tester.tap(find.byKey(const Key('open_search_button')));
          await tester.pumpAndSettle();
          expect(find.byType(ArticleSearchPage), findsOneWidget);

          await tester.enterText(
            find.byKey(const Key('article_search_input')),
            'Craftsmanship',
          );
          await tester.testTextInput.receiveAction(TextInputAction.search);
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('search_result_art-02')), findsOneWidget);

          // 清除输入后应展示“最近搜索”及刚提交的历史词
          await tester.tap(find.byKey(const Key('search_clear_input_button')));
          await tester.pumpAndSettle();
          expect(find.text('最近搜索'), findsOneWidget);
          expect(
            find.byKey(const Key('search_history_chip_Craftsmanship')),
            findsOneWidget,
          );
        },
      );

      testWidgets(
        'renders initial shimmer skeleton and pagination load-more compact shimmer with page summary',
        (WidgetTester tester) async {
          final db = AppDatabase.forTesting(NativeDatabase.memory());
          addTearDown(db.close);
          await tester.runAsync(() => SeedLoader.ensureSeeded(db));

          final demoUser = await tester.runAsync(
            () =>
                (db.select(db.users)
                      ..where((u) => u.email.equals(SeedLoader.demoUserEmail)))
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
                articleSkeletonDelayProvider.overrideWithValue(
                  const Duration(milliseconds: 480),
                ),
                articleLoadMoreDelayProvider.overrideWithValue(
                  const Duration(milliseconds: 360),
                ),
                authControllerProvider.overrideWith(
                  () => _StubAuthenticatedController(session),
                ),
                remoteDataSourceProvider.overrideWith((Ref ref) {
                  return MockRemoteDataSource(
                    tokenService: tokenService,
                    isOffline: () => ref.read(connectivityProvider),
                    latency: Duration.zero,
                  );
                }),
              ],
              child: MaterialApp(
                theme: buildReadFlowTheme(ReadFlowThemeMode.light),
                home: const ArticleListPage(),
              ),
            ),
          );

          // 首屏等待期内清晰展示骨架屏 Shimmer
          await tester.pump(const Duration(milliseconds: 120));
          expect(find.byKey(const Key('article_list_shimmer')), findsOneWidget);

          // 超过 480ms 骨架屏过渡后进入已加载列表并展示分页摘要
          await tester.pump(const Duration(milliseconds: 420));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          expect(find.byKey(const Key('article_list_shimmer')), findsNothing);
          expect(find.byKey(const Key('article_list_view')), findsOneWidget);

          final listScroll = find.descendant(
            of: find.byKey(const Key('article_list_view')),
            matching: find.byType(Scrollable),
          );

          // 1. 滚至第 1 页底部触发自动分页，展示紧凑骨架屏与“正在加载第 2 / 3 页…”
          await tester.scrollUntilVisible(
            find.byKey(const Key('article_load_more_shimmer')),
            260,
            scrollable: listScroll,
          );
          await tester.pump();
          expect(
            find.byKey(const Key('article_load_more_shimmer')),
            findsOneWidget,
          );
          expect(find.text('正在加载第 2 / 3 页…'), findsOneWidget);

          // 等待 360ms 分页加载完成，第 2 页数据追加
          await tester.pump(const Duration(milliseconds: 400));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(const Key('article_load_more_shimmer')),
            findsNothing,
          );

          // 2. 继续滚至第 2 页底部触发第 3 页分页加载
          await tester.scrollUntilVisible(
            find.byKey(const Key('article_load_more_shimmer')),
            260,
            scrollable: listScroll,
          );
          await tester.pump();
          expect(
            find.byKey(const Key('article_load_more_shimmer')),
            findsOneWidget,
          );
          expect(find.text('正在加载第 3 / 3 页…'), findsOneWidget);

          // 等待第 3 页加载完成，验证底部展示完整分页总数摘要
          await tester.pump(const Duration(milliseconds: 400));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pumpAndSettle();

          await tester.scrollUntilVisible(
            find.byKey(const Key('article_pagination_summary')),
            260,
            scrollable: listScroll,
          );
          await tester.pump();
          expect(find.text('没有更多文章了'), findsOneWidget);
        },
      );
    },
  );
}
