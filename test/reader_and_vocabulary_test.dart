import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/theme.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/offline_dictionary.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/core/utils/word_tokenizer.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_repository.dart';
import 'package:xdf_english_learning/features/reader/article_reader_page.dart';
import 'package:xdf_english_learning/features/reader/reader_models.dart';
import 'package:xdf_english_learning/features/reader/reader_repository.dart';
import 'package:xdf_english_learning/features/reader/reader_settings_provider.dart';
import 'package:xdf_english_learning/features/vocabulary/vocabulary_detail_page.dart';
import 'package:xdf_english_learning/features/vocabulary/vocabulary_list_page.dart';
import 'package:xdf_english_learning/features/vocabulary/vocabulary_repository.dart';

class _StubAuthenticatedController extends AuthController {
  _StubAuthenticatedController(this._session);

  final AuthSession _session;

  @override
  AuthState build() => AuthState.authenticated(_session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('WordTokenizer & ReaderSettings persistence', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    test('tokenizes English paragraphs losslessly and extracts full sentence context', () {
      const paragraph =
          "Quiet streets feel calmer. Commuters' daily journeys turn more resilient, especially in Copenhagen!";
      final tokens = WordTokenizer.tokenize(paragraph);

      // 无损拼接还原原段落
      expect(tokens.map((WordToken t) => t.text).join(), paragraph);

      final commutersToken = tokens.firstWhere(
        (WordToken t) => t.isWord && t.text.startsWith('Commuters'),
      );
      expect(commutersToken.normalizedWord, 'commuters');

      final resilientToken = tokens.firstWhere(
        (WordToken t) => t.isWord && t.normalizedWord == 'resilient',
      );
      final sentence = WordTokenizer.extractSentenceContext(
        paragraph,
        resilientToken.startOffset,
      );
      expect(
        sentence,
        "Commuters' daily journeys turn more resilient, especially in Copenhagen!",
      );
    });

    test('persists 4 font sizes, 3 line heights, and 3 theme modes via SharedPreferences', () async {
      final container1 = ProviderContainer();
      addTearDown(container1.dispose);
      await container1.read(readerSettingsProvider.notifier).loadFromPrefs();

      await container1.read(readerSettingsProvider.notifier).setFontSize(21.0);
      await container1.read(readerSettingsProvider.notifier).setLineHeight(2.0);
      await container1
          .read(readerSettingsProvider.notifier)
          .setThemeMode(ReadFlowThemeMode.sepia);

      expect(container1.read(readerSettingsProvider).fontSize, 21.0);
      expect(container1.read(readerSettingsProvider).lineHeight, 2.0);
      expect(
        container1.read(readerSettingsProvider).themeMode,
        ReadFlowThemeMode.sepia,
      );

      // 模拟重启：全新容器恢复持久化排版设置
      final container2 = ProviderContainer();
      addTearDown(container2.dispose);
      await container2.read(readerSettingsProvider.notifier).loadFromPrefs();

      final restored = container2.read(readerSettingsProvider);
      expect(restored.fontSize, 21.0);
      expect(restored.lineHeight, 2.0);
      expect(restored.themeMode, ReadFlowThemeMode.sepia);
    });
  });

  group('ReaderRepository caching, version upgrade, 99% cap & streak days', () {
    test('handles cache hit, online on-demand caching, offline fallback, and version upgrade preserving progress', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await SeedLoader.ensureSeeded(db);

      var offline = false;
      final tokenService = MockTokenService();
      final token = tokenService.issueToken(
        userId: SeedLoader.demoUserId,
        email: SeedLoader.demoUserEmail,
      );
      final remote = MockRemoteDataSource(
        tokenService: tokenService,
        isOffline: () => offline,
        latency: Duration.zero,
      );
      final repo = ReaderRepository(db: db, remote: remote);

      // 1. 预缓存文章（art-01）即使离线也直接命中本地缓存
      offline = true;
      final cachedHit = await repo.loadArticleForReading(
        articleId: 'art-01',
        userId: SeedLoader.demoUserId,
        token: token,
        isOffline: offline,
      );
      expect(cachedHit.status, ArticleLoadStatus.readyFromCache);
      expect(cachedHit.article?.content, isNotEmpty);

      // 2. 离线点击未缓存文章（art-05）返回友好离线空态
      final offlineUncached = await repo.loadArticleForReading(
        articleId: 'art-05',
        userId: SeedLoader.demoUserId,
        token: token,
        isOffline: offline,
      );
      expect(offlineUncached.status, ArticleLoadStatus.offlineUncached);
      expect(offlineUncached.offlineMessage, contains('当前处于离线模式，该文章尚未缓存正文'));

      // 3. 在线打开未缓存文章（art-04）自动拉取正文并写入 SQLite 缓存
      offline = false;
      final onDemand = await repo.loadArticleForReading(
        articleId: 'art-04',
        userId: SeedLoader.demoUserId,
        token: token,
        isOffline: offline,
      );
      expect(onDemand.status, ArticleLoadStatus.readyFromRemote);
      expect(onDemand.article?.isCached, 1);
      expect(onDemand.article?.cachedVersion, 1);
      expect(onDemand.article?.content, isNotEmpty);

      // 先写入旧进度与生词，再模拟远端版本升级
      await repo.saveProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-04',
        progressRatio: 0.6,
        scrollOffset: 360.0,
        anchorParagraphIdx: 3,
        totalReadSeconds: 120,
      );
      await db.upsertVocabulary(
        id: 'vocab-edge',
        userId: SeedLoader.demoUserId,
        word: 'latency',
        meaning: 'n. 延迟',
        articleId: 'art-04',
        paragraphIdx: 2,
      );

      remote.bumpArticleRemoteVersion(
        'art-04',
        appendedNote: 'Version 2 refreshed paragraph.',
      );
      // 模拟列表刷新同步了最新 remote_version = 2
      await db.customStatement(
        "UPDATE articles SET remote_version = 2 WHERE id = 'art-04'",
      );

      final upgraded = await repo.loadArticleForReading(
        articleId: 'art-04',
        userId: SeedLoader.demoUserId,
        token: token,
        isOffline: false,
      );
      expect(upgraded.status, ArticleLoadStatus.readyFromRemote);
      expect(upgraded.article?.cachedVersion, 2);
      expect(
        upgraded.article?.content,
        contains('Version 2 refreshed paragraph.'),
      );
      // 确认既有进度与生词完整保留
      expect(upgraded.progress?.anchorParagraphIdx, 3);
      expect(upgraded.progress?.totalReadSeconds, 120);
      expect(await db.select(db.vocabulary).get(), hasLength(1));
    });

    test('caps incomplete progress at 0.99, preserves first completed_at, and computes consecutive streak days', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      await SeedLoader.ensureSeeded(db);

      var now = DateTime(2026, 12, 29, 20, 0);
      final tokenService = MockTokenService();
      final remote = MockRemoteDataSource(
        tokenService: tokenService,
        isOffline: () => false,
        latency: Duration.zero,
      );
      final repo = ReaderRepository(db: db, remote: remote, clock: () => now);

      // 滚动至 1.0 但未点击「阅读完成」，进度上限必须锁死在 0.99
      final capped = await repo.saveProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-01',
        progressRatio: 1.0,
        scrollOffset: 900,
        anchorParagraphIdx: 5,
        totalReadSeconds: 200,
      );
      expect(capped.progressRatio, 0.99);
      expect(capped.isCompleted, 0);
      expect(capped.completedAt, isNull);

      // 预置前两天（12/27、12/28）的完读记录用于验证连续 3 天打卡
      await db.upsertReadingProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-02',
        progressRatio: 1.0,
        scrollOffset: 800,
        isCompleted: 1,
        completedAt: DateTime(2026, 12, 28, 18, 0).millisecondsSinceEpoch,
        totalReadSeconds: 180,
        lastReadAt: DateTime(2026, 12, 28, 18, 0).millisecondsSinceEpoch,
      );
      await db.upsertReadingProgress(
        userId: SeedLoader.demoUserId,
        articleId: 'art-03',
        progressRatio: 1.0,
        scrollOffset: 750,
        isCompleted: 1,
        completedAt: DateTime(2026, 12, 27, 9, 30).millisecondsSinceEpoch,
        totalReadSeconds: 150,
        lastReadAt: DateTime(2026, 12, 27, 9, 30).millisecondsSinceEpoch,
      );

      // 首次点击「阅读完成」
      final firstSummary = await repo.markArticleCompleted(
        userId: SeedLoader.demoUserId,
        articleId: 'art-01',
        scrollOffset: 920,
        anchorParagraphIdx: 5,
        totalReadSeconds: 240,
        sessionReadSeconds: 240,
        nextArticleId: 'art-02',
      );
      expect(firstSummary.isFirstCompletion, isTrue);
      expect(firstSummary.streakDays, 3);

      final firstStored =
          await (db.select(db.readingProgress)..where(
                (tbl) =>
                    tbl.userId.equals(SeedLoader.demoUserId) &
                    tbl.articleId.equals('art-01'),
              ))
              .getSingle();
      expect(firstStored.progressRatio, 1.0);
      expect(firstStored.isCompleted, 1);
      final firstCompletedAt = firstStored.completedAt!;

      // 1 小时后重复点击「阅读完成」，不得覆盖首次 completed_at
      now = now.add(const Duration(hours: 1));
      final secondSummary = await repo.markArticleCompleted(
        userId: SeedLoader.demoUserId,
        articleId: 'art-01',
        scrollOffset: 920,
        anchorParagraphIdx: 5,
        totalReadSeconds: 260,
        sessionReadSeconds: 20,
        nextArticleId: 'art-02',
      );
      expect(secondSummary.isFirstCompletion, isFalse);

      final secondStored =
          await (db.select(db.readingProgress)..where(
                (tbl) =>
                    tbl.userId.equals(SeedLoader.demoUserId) &
                    tbl.articleId.equals('art-01'),
              ))
              .getSingle();
      expect(secondStored.completedAt, firstCompletedAt);
      expect(secondStored.totalReadSeconds, 260);
    });
  });

  group('Vocabulary collect, filter, detail (no audio button), revive & jump-back', () {
    setUp(() {
      SharedPreferences.setMockInitialValues(<String, Object>{});
    });

    testWidgets(
      'collects word, filters list, opens detail without audio icon, soft-deletes/revives, and jumps back to reader',
      (WidgetTester tester) async {
        final db = AppDatabase.forTesting(NativeDatabase.memory());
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
        final dict = OfflineDictionary();
        final vocabRepo = VocabularyRepository(db: db, dictionary: dict);

        // 1. 收藏生词（含软删除后再收藏复活幂等验证）
        await tester.runAsync(() async {
          final entry = await vocabRepo.lookupWord('resilient');
          await vocabRepo.collectWord(
            userId: demoUser.id,
            word: entry.word,
            phonetic: entry.phonetic,
            meaning: entry.formattedMeaning,
            articleId: 'art-01',
            paragraphIdx: 5,
            sentenceContext:
                'Acoustic comfort makes urban life more resilient and humane.',
          );
          await vocabRepo.softDeleteWord(
            userId: demoUser.id,
            normalizedWord: 'resilient',
          );
          await vocabRepo.collectWord(
            userId: demoUser.id,
            word: entry.word,
            phonetic: entry.phonetic,
            meaning: entry.formattedMeaning,
            articleId: 'art-01',
            paragraphIdx: 5,
            sentenceContext:
                'Acoustic comfort makes urban life more resilient and humane.',
          );

          final craft = await vocabRepo.lookupWord('craftsmanship');
          await vocabRepo.collectWord(
            userId: demoUser.id,
            word: craft.word,
            phonetic: craft.phonetic,
            meaning: craft.formattedMeaning,
            articleId: 'art-02',
            paragraphIdx: 1,
            sentenceContext: 'The secret lies in how slow craftsmanship restructures unit economics.',
          );
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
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
              home: const VocabularyListPage(),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        // 2. 生词本列表渲染与计数验证
        expect(find.text('已收藏 2 词'), findsOneWidget);
        expect(find.byKey(const Key('vocab_card_resilient')), findsOneWidget);
        expect(
          find.byKey(const Key('vocab_card_craftsmanship')),
          findsOneWidget,
        );

        // 3. 关键词搜索过滤验证
        await tester.tap(find.byKey(const Key('vocab_search_toggle_button')));
        await tester.pump();
        await tester.enterText(
          find.byKey(const Key('vocab_search_input')),
          'resil',
        );
        await tester.pump();
        expect(find.byKey(const Key('vocab_card_resilient')), findsOneWidget);
        expect(find.byKey(const Key('vocab_card_craftsmanship')), findsNothing);

        // 4. 点击进入生词详情页并验证无空喇叭/音频图标按钮
        await tester.tap(find.byKey(const Key('vocab_card_resilient')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        expect(find.byType(VocabularyDetailPage), findsOneWidget);
        expect(find.text('生词详情'), findsOneWidget);
        expect(find.byIcon(Icons.volume_up), findsNothing);
        expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
        expect(find.byIcon(Icons.volume_up_rounded), findsNothing);
        expect(find.byIcon(Icons.campaign_outlined), findsNothing);

        // 5. 点击「跳回原文 →」打开文章详情页并渲染目标段落与脉冲高亮
        await tester.ensureVisible(
          find.byKey(const Key('vocab_detail_jump_button')),
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('vocab_detail_jump_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump(const Duration(milliseconds: 1600));

        expect(find.byType(ArticleReaderPage), findsOneWidget);
        expect(
          find.text('How Quiet Cities Redesign Urban Soundscapes'),
          findsWidgets,
        );

        // 释放页面以清理 Drift 流订阅与心跳定时器后再关闭内存数据库
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await db.close();
      },
    );

    testWidgets(
      'restores exact scroll offset and percentage (e.g. 46%) on immediate exit and re-entry',
      (WidgetTester tester) async {
        tester.view.physicalSize = const Size(412, 780);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final db = AppDatabase.forTesting(NativeDatabase.memory());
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

        final overrides = [
          appDatabaseProvider.overrideWithValue(db),
          authControllerProvider.overrideWith(
            () => _StubAuthenticatedController(session),
          ),
          remoteDataSourceProvider.overrideWith(
            (Ref ref) => MockRemoteDataSource(
              tokenService: tokenService,
              isOffline: () => ref.read(connectivityProvider),
              latency: Duration.zero,
            ),
          ),
        ];

        Widget buildHarness() {
          return ProviderScope(
            overrides: overrides,
            child: MaterialApp(
              theme: buildReadFlowTheme(ReadFlowThemeMode.light),
              home: Builder(
                builder: (BuildContext context) {
                  return Scaffold(
                    body: Center(
                      child: FilledButton(
                        key: const Key('open_reader_btn'),
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  const ArticleReaderPage(articleId: 'art-01'),
                            ),
                          );
                        },
                        child: const Text('Open'),
                      ),
                    ),
                  );
                },
              ),
            ),
          );
        }

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        // 1. 进入阅读页并滚动至精确 46% 位置
        await tester.tap(find.byKey(const Key('open_reader_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        final scrollView1 = tester.widget<CustomScrollView>(
          find.byKey(const Key('reader_scroll_view')),
        );
        final controller1 = scrollView1.controller!;
        final maxExtent1 = controller1.position.maxScrollExtent;
        expect(maxExtent1, greaterThan(200));

        final targetOffset = maxExtent1 * 0.46;
        controller1.jumpTo(targetOffset);
        await tester.pump();

        // 不等待 300ms 防抖，直接点击返回按钮退出
        await tester.tap(find.byKey(const Key('reader_back_button')));
        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        // 验证数据库立即精确落库 46% 与像素偏移
        final saved = await tester.runAsync(
          () =>
              (db.select(db.readingProgress)..where(
                    (tbl) =>
                        tbl.userId.equals(demoUser.id) &
                        tbl.articleId.equals('art-01'),
                  ))
                  .getSingle(),
        );
        expect(saved!.progressRatio, closeTo(0.46, 0.005));
        expect(saved.scrollOffset, closeTo(targetOffset, 1.0));

        // 2. 立即重进同一文章，验证精确恢复到 46% 而非退回到段首（如 41%）
        await tester.tap(find.byKey(const Key('open_reader_btn')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pumpAndSettle();

        final scrollView2 = tester.widget<CustomScrollView>(
          find.byKey(const Key('reader_scroll_view')),
        );
        final controller2 = scrollView2.controller!;
        final restoredOffset = controller2.offset;
        final restoredRatio =
            restoredOffset / controller2.position.maxScrollExtent;

        expect(restoredOffset, closeTo(targetOffset, 1.0));
        expect(restoredRatio, closeTo(0.46, 0.005));

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(db.close);
      },
    );
  });
}
