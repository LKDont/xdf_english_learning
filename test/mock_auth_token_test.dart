import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/app.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/core/utils/password_hasher.dart';
import 'package:xdf_english_learning/features/articles/article_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PasswordHasher & MockTokenService', () {
    test('hashes password with unique random salt and verifies accurately', () {
      final saltA = PasswordHasher.generateSalt();
      final saltB = PasswordHasher.generateSalt();
      expect(saltA, hasLength(32));
      expect(saltA, isNot(saltB));

      final hash = PasswordHasher.hashPassword('ReadFlow2026!', saltA);
      expect(
        PasswordHasher.verifyPassword(
          password: 'ReadFlow2026!',
          salt: saltA,
          expectedHash: hash,
        ),
        isTrue,
      );
      expect(
        PasswordHasher.verifyPassword(
          password: 'WrongPassword',
          salt: saltA,
          expectedHash: hash,
        ),
        isFalse,
      );
    });

    test('issues HS256 JWT-like token and rejects tampered, malformed, and expired tokens', () {
      final service = MockTokenService();
      final issuedAt = DateTime.utc(2026, 12, 29, 10, 0, 0);

      final token = service.issueToken(
        userId: 'user-123',
        email: 'alex@readflow.app',
        now: issuedAt,
      );

      final parts = token.split('.');
      expect(parts, hasLength(3));
      expect(token.contains('='), isFalse);

      // 校验合法 Token（含 Bearer 前缀兼容）
      final valid = service.verifyToken(
        MockTokenService.formatBearerHeader(token),
        now: issuedAt.add(const Duration(days: 6)),
      );
      expect(valid.isValid, isTrue);
      expect(valid.status, MockTokenStatus.valid);
      expect(valid.claims?.sub, 'user-123');
      expect(valid.claims?.email, 'alex@readflow.app');
      expect(valid.claims?.jti, isNotEmpty);

      // 校验篡改载荷后被签名校验拦截
      final tamperedPayload = base64Url
          .encode(
            utf8.encode(
              jsonEncode(<String, Object>{
                'sub': 'admin-999',
                'email': 'hacker@readflow.app',
                'iat': valid.claims!.iat,
                'exp': valid.claims!.exp,
                'jti': valid.claims!.jti,
              }),
            ),
          )
          .replaceAll('=', '');
      final tamperedToken = '${parts[0]}.$tamperedPayload.${parts[2]}';
      final tamperedResult = service.verifyToken(
        tamperedToken,
        now: issuedAt.add(const Duration(hours: 1)),
      );
      expect(tamperedResult.isValid, isFalse);
      expect(tamperedResult.status, MockTokenStatus.invalidSignature);

      // 校验过期 Token 被拒绝（超过 7 天）
      final expiredResult = service.verifyToken(
        token,
        now: issuedAt.add(const Duration(days: 7, seconds: 1)),
      );
      expect(expiredResult.isValid, isFalse);
      expect(expiredResult.status, MockTokenStatus.expired);

      // 校验格式非法 Token 被拒绝
      final malformed = service.verifyToken('not-a-jwt');
      expect(malformed.isValid, isFalse);
      expect(malformed.status, MockTokenStatus.malformed);
    });
  });

  group('AuthRepository & MockRemoteDataSource', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('supports register, duplicate email rejection, login, cold-start restore, and data-preserving logout', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      final tokenService = MockTokenService();
      final repo = AuthRepository(db: db, tokenService: tokenService);

      // 首次冷启动：自动导入种子且尚未登录
      final initialSession = await repo.restoreSession();
      expect(initialSession, isNull);

      // 注册新账号成功并签发持久化 Token
      final registered = await repo.register(
        nickname: 'Alex',
        email: 'Alex@ReadFlow.app',
        password: 'Password123',
        confirmPassword: 'Password123',
      );
      expect(registered.user.email, 'alex@readflow.app');
      expect(registered.user.nickname, 'Alex');
      expect(tokenService.verifyToken(registered.token).isValid, isTrue);

      // 重复邮箱注册应被拒绝
      await expectLater(
        repo.register(
          nickname: 'Alex 2',
          email: 'alex@readflow.app',
          password: 'Password123',
          confirmPassword: 'Password123',
        ),
        throwsA(isA<AuthException>()),
      );

      // 写入该用户的本地阅读进度与生词，验证退出登录后数据不丢失
      await db.upsertReadingProgress(
        userId: registered.user.id,
        articleId: 'art-01',
        progressRatio: 0.5,
        scrollOffset: 300,
        lastReadAt: 1767000000000,
      );
      await db.upsertVocabulary(
        id: 'v-1',
        userId: registered.user.id,
        word: 'resilient',
        meaning: 'adj. 有韧性的',
        articleId: 'art-01',
      );

      // 模拟冷启动恢复登录态（离线场景下不访问网络即可恢复）
      final restored = await repo.restoreSession();
      expect(restored, isNotNull);
      expect(restored!.user.id, registered.user.id);
      expect(restored.token, registered.token);

      // 退出登录仅清空 Token，保留 SQLite 中的用户学习记录
      await repo.logout();
      expect(await repo.restoreSession(), isNull);
      expect(await db.select(db.readingProgress).get(), hasLength(1));
      expect(await db.select(db.vocabulary).get(), hasLength(1));

      // 使用预置演示账号登录成功
      final demoSession = await repo.login(
        email: SeedLoader.demoUserEmail,
        password: SeedLoader.demoUserPassword,
      );
      expect(demoSession.user.email, SeedLoader.demoUserEmail);
    });

    test('triggers automatic logout on 401 and blocks requests when simulated offline', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          remoteDataSourceProvider.overrideWith((Ref ref) {
            return MockRemoteDataSource(
              tokenService: ref.watch(mockTokenServiceProvider),
              isOffline: () => ref.read(connectivityProvider),
              latency: Duration.zero,
              onUnauthorized: () {
                ref.read(authControllerProvider.notifier).handleUnauthorized();
              },
            );
          }),
        ],
      );
      addTearDown(container.dispose);

      // 等待初始化与种子导入完成
      await container.read(authControllerProvider.notifier).bootstrap();
      final loggedIn = await container
          .read(authControllerProvider.notifier)
          .login(
            email: SeedLoader.demoUserEmail,
            password: SeedLoader.demoUserPassword,
          );
      expect(loggedIn, isTrue);

      final validToken = container.read(authControllerProvider).session!.token;
      final remote = container.read(remoteDataSourceProvider);

      // 在线 + 合法 Token 正常获取目录与正文，并支持版本号递增
      final catalog = await remote.fetchArticleCatalog(token: validToken);
      expect(catalog, hasLength(16));
      final detailV1 = await remote.fetchArticleDetail(
        token: validToken,
        articleId: 'art-04',
      );
      expect(detailV1.remoteVersion, 1);
      expect(detailV1.content, isNotEmpty);

      remote.bumpArticleRemoteVersion(
        'art-04',
        appendedNote: 'Updated edge note.',
      );
      final detailV2 = await remote.fetchArticleDetail(
        token: validToken,
        articleId: 'art-04',
      );
      expect(detailV2.remoteVersion, 2);
      expect(detailV2.content, contains('Updated edge note.'));

      // 切换模拟断网后，远端请求抛出 OfflineNetworkException
      container.read(connectivityProvider.notifier).setSimulatedOffline(true);
      await expectLater(
        remote.fetchArticleCatalog(token: validToken),
        throwsA(isA<OfflineNetworkException>()),
      );

      // 恢复在线，使用非法 Token 触发 401 并自动登出清理状态
      container.read(connectivityProvider.notifier).setSimulatedOffline(false);
      await expectLater(
        remote.fetchArticleCatalog(token: 'invalid.token.value'),
        throwsA(isA<UnauthorizedException>()),
      );
      // 等待 401 异步登出完成
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        container.read(authControllerProvider).status,
        AuthStatus.unauthenticated,
      );
    });

    test(
      'still seeds and registers cleanly when SharedPreferences throws',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final tokenService = MockTokenService();
        final repo = AuthRepository(
          db: db,
          tokenService: tokenService,
          prefsFactory: () => Future<SharedPreferences>.error(
            StateError('SharedPreferences unavailable'),
          ),
        );

        // 即使 KV 插件异常，冷启动也应完成种子导入并降级到未登录态
        expect(await repo.restoreSession(), isNull);
        expect(await db.select(db.articles).get(), hasLength(16));

        // 首次注册不应因 KV 写入异常导致“账号已落库却报注册失败”
        final session = await repo.register(
          nickname: 'Kidon',
          email: 'lkdont@163.com',
          password: 'Xdf@2026',
          confirmPassword: 'Xdf@2026',
        );
        expect(session.user.email, 'lkdont@163.com');
        expect(tokenService.verifyToken(session.token).isValid, isTrue);
      },
    );

    testWidgets(
      'completes end-to-end registration from LoginPage to MainShellPage',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              articleSkeletonDelayProvider.overrideWithValue(Duration.zero),
            ],
            child: const ReadFlowApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('goto_register_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('register_nickname_field')),
          'Kidon',
        );
        await tester.enterText(
          find.byKey(const Key('register_email_field')),
          'lkdont@163.com',
        );
        await tester.enterText(
          find.byKey(const Key('register_password_field')),
          'Xdf@2026',
        );
        await tester.enterText(
          find.byKey(const Key('register_confirm_password_field')),
          'Xdf@2026',
        );

        await tester.tap(find.byKey(const Key('register_submit_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        expect(find.text('发现阅读'), findsOneWidget);
        expect(find.text('注册失败，请稍后重试'), findsNothing);
        expect(find.text('该邮箱已被注册，请直接登录'), findsNothing);
      },
    );

    test(
      'still seeds and registers cleanly when SharedPreferences throws',
      () async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);
        final tokenService = MockTokenService();
        final repo = AuthRepository(
          db: db,
          tokenService: tokenService,
          prefsFactory: () => Future<SharedPreferences>.error(
            StateError('SharedPreferences unavailable'),
          ),
        );

        // 即使 KV 插件异常，冷启动也应完成种子导入并降级到未登录态
        expect(await repo.restoreSession(), isNull);
        expect(await db.select(db.articles).get(), hasLength(16));

        // 首次注册不应因 KV 写入异常导致“账号已落库却报注册失败”
        final session = await repo.register(
          nickname: 'Kidon',
          email: 'lkdont@163.com',
          password: 'Xdf@2026',
          confirmPassword: 'Xdf@2026',
        );
        expect(session.user.email, 'lkdont@163.com');
        expect(tokenService.verifyToken(session.token).isValid, isTrue);
      },
    );

    testWidgets(
      'completes end-to-end registration from LoginPage to MainShellPage',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
        addTearDown(db.close);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              articleSkeletonDelayProvider.overrideWithValue(Duration.zero),
            ],
            child: const ReadFlowApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const Key('goto_register_button')));
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const Key('register_nickname_field')),
          'Kidon',
        );
        await tester.enterText(
          find.byKey(const Key('register_email_field')),
          'lkdont@163.com',
        );
        await tester.enterText(
          find.byKey(const Key('register_password_field')),
          'Xdf@2026',
        );
        await tester.enterText(
          find.byKey(const Key('register_confirm_password_field')),
          'Xdf@2026',
        );

        await tester.tap(find.byKey(const Key('register_submit_button')));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        expect(find.text('发现阅读'), findsOneWidget);
        expect(find.text('注册失败，请稍后重试'), findsNothing);
        expect(find.text('该邮箱已被注册，请直接登录'), findsNothing);
      },
    );
  });
}
