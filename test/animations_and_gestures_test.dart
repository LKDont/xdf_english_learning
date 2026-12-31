import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xdf_english_learning/app/main_shell_page.dart';
import 'package:xdf_english_learning/app/theme.dart';
import 'package:xdf_english_learning/core/animations/anim_constants.dart';
import 'package:xdf_english_learning/core/animations/bounce_button.dart';
import 'package:xdf_english_learning/core/animations/celebration_overlay.dart';
import 'package:xdf_english_learning/core/animations/interactive_route.dart';
import 'package:xdf_english_learning/core/animations/stagger_item.dart';
import 'package:xdf_english_learning/core/db/app_database.dart';
import 'package:xdf_english_learning/core/db/database_providers.dart';
import 'package:xdf_english_learning/core/db/seed_loader.dart';
import 'package:xdf_english_learning/core/mock/connectivity_service.dart';
import 'package:xdf_english_learning/core/mock/mock_remote_client.dart';
import 'package:xdf_english_learning/core/mock/mock_token_service.dart';
import 'package:xdf_english_learning/core/utils/word_tokenizer.dart';
import 'package:xdf_english_learning/features/articles/article_list_page.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';
import 'package:xdf_english_learning/features/auth/auth_repository.dart';
import 'package:xdf_english_learning/features/reader/article_reader_page.dart';
import 'package:xdf_english_learning/features/reader/reader_models.dart';
import 'package:xdf_english_learning/features/reader/widgets/completion_celebration_dialog.dart';
import 'package:xdf_english_learning/features/reader/widgets/interactive_paragraph.dart';

class _StubAuthController extends AuthController {
  _StubAuthController(this._session);

  final AuthSession _session;

  @override
  AuthState build() => AuthState.authenticated(_session);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('InteractiveArticleRoute right-swipe gesture & spring cancel', () {
    testWidgets(
      'cancels with spring rebound on <30% drag, preserves vertical scroll, and pops on >30% drag',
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
        final token = tokenService.issueToken(
          userId: demoUser!.id,
          email: demoUser.email,
        );
        final session = AuthSession(user: demoUser, token: token);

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
            ],
            child: MaterialApp(
              theme: buildReadFlowTheme(ReadFlowThemeMode.light),
              home: const ArticleListPage(),
            ),
          ),
        );

        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 700));

        // 1. 从文章列表点击进入预缓存文章阅读页（触发 InteractiveArticleRoute + Hero）
        final firstCard = find.byKey(const Key('article_card_art-01'));
        expect(firstCard, findsOneWidget);
        await tester.tap(firstCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        expect(find.byType(ArticleReaderPage), findsOneWidget);
        expect(find.byKey(const Key('reader_scroll_view')), findsOneWidget);

        // 2. 向右慢速拖动约 15% 屏宽（800px * 0.15 = 120px，含 slop < 30% 阈值）并松手 → 弹簧回弹取消
        final size = tester.getSize(find.byType(ArticleReaderPage));
        final cancelGesture = await tester.startGesture(
          Offset(60, size.height * 0.5),
        );
        await cancelGesture.moveBy(const Offset(30, 0));
        await tester.pump(const Duration(milliseconds: 24));
        await cancelGesture.moveBy(const Offset(45, 0));
        await tester.pump(const Duration(milliseconds: 24));
        await cancelGesture.moveBy(const Offset(45, 0));
        await tester.pump(const Duration(milliseconds: 48));
        await cancelGesture.up();
        // 推进弹簧回弹动画完全稳定
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }

        expect(find.byType(ArticleReaderPage), findsOneWidget);

        // 3. 在阅读页垂直滑动正文 → 正常滚动且不误触发右滑退出
        final scrollView = find.byKey(const Key('reader_scroll_view'));
        final scrollable = tester.widget<CustomScrollView>(scrollView);
        final beforeOffset = scrollable.controller!.offset;
        await tester.drag(scrollView, const Offset(0, -240));
        await tester.pump(const Duration(milliseconds: 120));
        expect(scrollable.controller!.offset, greaterThan(beforeOffset));
        expect(find.byType(ArticleReaderPage), findsOneWidget);

        // 4. 向右拖动约 48% 屏宽（> 30% 阈值）并松手 → 保持 userGestureInProgress 平滑滑出离场（不触发半程 Hero 跳变）
        final navigatorState = tester.state<NavigatorState>(
          find.byType(Navigator),
        );
        final dismissDistance = size.width * 0.52;
        final dismissGesture = await tester.startGesture(
          Offset(40, size.height * 0.5),
        );
        for (var step = 0; step < 6; step++) {
          await dismissGesture.moveBy(Offset(dismissDistance / 6, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(navigatorState.userGestureInProgress, isTrue);
        await dismissGesture.up();
        // 松手后离场动画期间保持手势态（防止 HeroController 抢占隐藏底层列表封面）
        await tester.pump(const Duration(milliseconds: 32));
        expect(navigatorState.userGestureInProgress, isTrue);

        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }

        expect(find.byType(ArticleReaderPage), findsNothing);
        expect(navigatorState.userGestureInProgress, isFalse);
        expect(
          InteractiveArticleRoute.interactiveParallaxListenable.value,
          0.0,
        );
        expect(find.text('发现阅读'), findsOneWidget);

        // 5. 进入普通 MaterialPageRoute 页面（如搜索页）并返回时，不触发底层 SecondaryRouteParallax 缩放
        await tester.tap(find.byKey(const Key('open_search_button')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          InteractiveArticleRoute.interactiveParallaxListenable.value,
          0.0,
        );
        await tester.pumpAndSettle();
        Navigator.of(
          tester.element(find.byKey(const Key('article_search_input'))),
        ).pop();
        await tester.pump(const Duration(milliseconds: 120));
        expect(
          InteractiveArticleRoute.interactiveParallaxListenable.value,
          0.0,
        );
        await tester.pumpAndSettle();

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(db.close);
      },
    );

    testWidgets(
      'preserves MainShellPage and ArticleListPage state, scroll offset, and card opacity during right-swipe dismiss (no list flash)',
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
        final token = tokenService.issueToken(
          userId: demoUser!.id,
          email: demoUser.email,
        );
        final session = AuthSession(user: demoUser, token: token);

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
            ],
            child: MaterialApp(
              theme: buildReadFlowTheme(ReadFlowThemeMode.light),
              home: const MainShellPage(),
            ),
          ),
        );

        await tester.pump();
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 900));

        // 记录首页 ArticleListPage 的原始 State 实例，验证整个拖拽与返回周期内绝不卸载重建
        final originalListState = tester.state(find.byType(ArticleListPage));
        final listViewFinder = find.byKey(const Key('article_list_view'));
        expect(listViewFinder, findsOneWidget);

        // 先向下滚动一定距离，确认拖拽返回后列表滚动位置不被重置
        await tester.drag(listViewFinder, const Offset(0, -120));
        await tester.pump(const Duration(milliseconds: 120));
        final listViewBefore = tester.widget<ListView>(listViewFinder);
        final scrollOffsetBefore = listViewBefore.controller!.offset;
        expect(scrollOffsetBefore, greaterThan(40));

        // 点击当前可见文章卡片进入阅读页
        final targetCard = find.byKey(const Key('article_card_art-01'));
        expect(targetCard, findsOneWidget);
        await tester.tap(targetCard);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 420));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 120)),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));
        expect(find.byType(ArticleReaderPage), findsOneWidget);

        // 开始右滑拖拽（跨越 SecondaryRouteParallax 的 t > 0 边界）并拖拽超过 30% 松手返回
        final size = tester.getSize(find.byType(ArticleReaderPage));
        final dismissDistance = size.width * 0.52;
        final dismissGesture = await tester.startGesture(
          Offset(40, size.height * 0.5),
        );
        for (var step = 0; step < 6; step++) {
          await dismissGesture.moveBy(Offset(dismissDistance / 6, 0));
          await tester.pump(const Duration(milliseconds: 16));
        }

        // 拖拽进行中：视差进度 > 0，且底层 ArticleListPage State 保持同一实例、滚动位置未重置
        expect(
          InteractiveArticleRoute.interactiveParallaxListenable.value,
          greaterThan(0.0),
        );
        expect(
          identical(
            tester.state(find.byType(ArticleListPage)),
            originalListState,
          ),
          isTrue,
        );
        expect(
          tester.widget<ListView>(listViewFinder).controller!.offset,
          closeTo(scrollOffsetBefore, 0.5),
        );

        // 松手完成离场动画（跨越 SecondaryRouteParallax 的 t -> 0 边界）
        await dismissGesture.up();
        for (var i = 0; i < 15; i++) {
          await tester.pump(const Duration(milliseconds: 40));
        }
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)),
        );
        await tester.pump();

        // 返回完成后：ArticleListPage 仍为同一 State 实例、滚动位置保持不变、卡片不重播淡入闪屏
        expect(find.byType(ArticleReaderPage), findsNothing);
        expect(
          InteractiveArticleRoute.interactiveParallaxListenable.value,
          0.0,
        );
        expect(
          identical(
            tester.state(find.byType(ArticleListPage)),
            originalListState,
          ),
          isTrue,
        );
        expect(
          tester.widget<ListView>(listViewFinder).controller!.offset,
          closeTo(scrollOffsetBefore, 0.5),
        );
        // 所有可见 StaggerItem 均保持完全不透明（不出现 opacity == 0 的重新入场闪烁）
        for (final opacity in tester.widgetList<Opacity>(
          find.descendant(
            of: listViewFinder,
            matching: find.byType(Opacity),
          ),
        )) {
          expect(opacity.opacity, closeTo(1.0, 0.001));
        }

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 500));
        await tester.runAsync(db.close);
      },
    );
  });

  group('StaggerItem anti-reuse flash behavior', () {
    testWidgets(
      'animates first 6 items per batch and skips animation for >=6 or already-played items',
      (WidgetTester tester) async {
        final started = <int>[];

        await tester.pumpWidget(
          MaterialApp(
            theme: buildReadFlowTheme(ReadFlowThemeMode.light),
            home: Scaffold(
              body: Column(
                children: <Widget>[
                  StaggerItem(
                    key: const Key('stagger_0'),
                    index: 0,
                    batchId: 1,
                    shouldAnimate: true,
                    onAnimationStarted: () => started.add(0),
                    child: const Text('Card 0'),
                  ),
                  StaggerItem(
                    key: const Key('stagger_5'),
                    index: 5,
                    batchId: 1,
                    shouldAnimate: true,
                    onAnimationStarted: () => started.add(5),
                    child: const Text('Card 5'),
                  ),
                  StaggerItem(
                    key: const Key('stagger_6'),
                    index: 6,
                    batchId: 1,
                    shouldAnimate: true,
                    onAnimationStarted: () => started.add(6),
                    child: const Text('Card 6'),
                  ),
                  StaggerItem(
                    key: const Key('stagger_reused'),
                    index: 1,
                    batchId: 1,
                    shouldAnimate: false,
                    onAnimationStarted: () => started.add(1),
                    child: const Text('Card Reused'),
                  ),
                ],
              ),
            ),
          ),
        );

        // 仅 index 0 与 5 满足前 6 项且未播放条件；index 6 超上限、reused 为 false 均直接跳过动画
        expect(started, <int>[0, 5]);

        // index 0 初始透明度为 0；index 6 与 reused 不包含 Opacity 淡入壳（直接静态呈现）
        final opacity0Start = tester.widget<Opacity>(
          find.descendant(
            of: find.byKey(const Key('stagger_0')),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity0Start.opacity, 0.0);

        expect(
          find.descendant(
            of: find.byKey(const Key('stagger_6')),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byKey(const Key('stagger_reused')),
            matching: find.byType(Opacity),
          ),
          findsNothing,
        );

        // 先推进 250ms 触发 index 5 的 225ms 延迟定时器，再推进 350ms 完成 280ms 渐入动画
        await tester.pump(const Duration(milliseconds: 250));
        await tester.pump(const Duration(milliseconds: 350));
        final opacity0End = tester.widget<Opacity>(
          find.descendant(
            of: find.byKey(const Key('stagger_0')),
            matching: find.byType(Opacity),
          ),
        );
        final opacity5End = tester.widget<Opacity>(
          find.descendant(
            of: find.byKey(const Key('stagger_5')),
            matching: find.byType(Opacity),
          ),
        );
        expect(opacity0End.opacity, closeTo(1.0, 0.001));
        expect(opacity5End.opacity, closeTo(1.0, 0.001));
      },
    );
  });

  group('CompletionCelebrationDialog 3-stage custom-painted animation', () {
    testWidgets(
      'renders checkmark ring and confetti CustomPaints cleanly across 0ms, 600ms, and 1200ms',
      (WidgetTester tester) async {
        const summary = CompletionSummary(
          sessionReadSeconds: 95,
          totalReadSeconds: 210,
          articleVocabCount: 4,
          streakDays: 3,
          isFirstCompletion: true,
          nextArticleId: 'art-02',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: buildReadFlowTheme(ReadFlowThemeMode.light),
            home: const Scaffold(
              body: CompletionCelebrationDialog(summary: summary),
            ),
          ),
        );

        // 0ms
        expect(
          find.byKey(const Key('celebration_checkmark_paint')),
          findsOneWidget,
        );
        expect(
          find.byKey(const Key('celebration_confetti_paint')),
          findsOneWidget,
        );

        // 600ms（中段：卡片已弹出、勾选画至后段、礼花抛洒中）
        await tester.pump(const Duration(milliseconds: 600));
        final checkPaintMid = tester.widget<CustomPaint>(
          find.byKey(const Key('celebration_checkmark_paint')),
        );
        final confettiPaintMid = tester.widget<CustomPaint>(
          find.byKey(const Key('celebration_confetti_paint')),
        );
        expect(checkPaintMid.painter, isA<CelebrationCheckmarkPainter>());
        expect(confettiPaintMid.painter, isA<ConfettiPainter>());
        expect(
          (checkPaintMid.painter! as CelebrationCheckmarkPainter).progress,
          greaterThan(0.5),
        );
        expect(
          (confettiPaintMid.painter! as ConfettiPainter).progress,
          greaterThan(0.2),
        );

        // 1200ms（结束帧：无异常且指标文案完整）
        await tester.pump(const Duration(milliseconds: 650));
        final checkPaintEnd = tester.widget<CustomPaint>(
          find.byKey(const Key('celebration_checkmark_paint')),
        );
        expect(
          (checkPaintEnd.painter! as CelebrationCheckmarkPainter).progress,
          closeTo(1.0, 0.001),
        );
        expect(find.text('太棒了！完成精读'), findsOneWidget);
        expect(find.text('4个'), findsOneWidget);
        expect(find.text('3天'), findsOneWidget);
      },
    );
  });

  group('BounceBookmarkButton micro-interaction', () {
    testWidgets(
      'plays 340ms keyframe scale bounce with burst particles and invokes callback',
      (WidgetTester tester) async {
        var collected = false;
        var tapCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: buildReadFlowTheme(ReadFlowThemeMode.light),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (BuildContext context, StateSetter setState) {
                  return Center(
                    child: BounceBookmarkButton(
                      key: const Key('test_bounce_bookmark'),
                      isCollected: collected,
                      onPressed: () {
                        tapCount++;
                        setState(() {
                          collected = !collected;
                        });
                      },
                    ),
                  );
                },
              ),
            ),
          ),
        );

        expect(find.byIcon(Icons.bookmark_border_rounded), findsOneWidget);

        await tester.tap(find.byKey(const Key('test_bounce_bookmark')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 120));

        expect(tapCount, 1);
        expect(collected, isTrue);
        expect(find.byIcon(Icons.bookmark_rounded), findsOneWidget);
        // 动画进行中应渲染粒子波纹画布
        expect(
          find.byKey(const Key('bounce_bookmark_burst_paint')),
          findsOneWidget,
        );

        // 完成 340ms 动画周期后粒子画布自动收敛卸载
        await tester.pump(AnimConstants.bookmarkBounceDuration);
        expect(
          find.byKey(const Key('bounce_bookmark_burst_paint')),
          findsNothing,
        );
      },
    );
  });

  group('Inflected word underline & pulse highlight compatibility', () {
    testWidgets(
      'underlines and pulse-highlights inflected word "redesigned" when root "redesign" is collected',
      (WidgetTester tester) async {
        const sentence = 'Urban planners redesigned noisy avenues calmly.';

        await tester.pumpWidget(
          MaterialApp(
            theme: buildReadFlowTheme(ReadFlowThemeMode.light),
            home: Scaffold(
              body: InteractiveParagraph(
                paragraph: sentence,
                paragraphIndex: 0,
                textStyle: ReadFlowTypography.readerBodyStyle(
                  color: ReadFlowColors.light.inkPrimary,
                  fontSize: 17,
                  lineHeight: 1.75,
                ),
                collectedWords: const <String>{'redesign'},
                onWordLongPress: (WordToken _, String _) {},
              ),
            ),
          ),
        );

        List<TextSpan> collectLeafSpans(InlineSpan span) {
          final result = <TextSpan>[];
          if (span is TextSpan) {
            if (span.text != null) {
              result.add(span);
            }
            final sub = span.children;
            if (sub != null) {
              for (final child in sub) {
                result.addAll(collectLeafSpans(child));
              }
            }
          }
          return result;
        }

        final richText = tester.widget<RichText>(find.byType(RichText));
        final children = collectLeafSpans(richText.text);

        final redesignedSpan = children.firstWhere(
          (TextSpan span) => span.text == 'redesigned',
        );
        final avenuesSpan = children.firstWhere(
          (TextSpan span) => span.text == 'avenues',
        );

        expect(redesignedSpan.style?.decoration, TextDecoration.underline);
        expect(
          redesignedSpan.style?.decorationStyle,
          TextDecorationStyle.dashed,
        );
        expect(avenuesSpan.style?.decoration, isNull);

        // 验证跳回原文传入词根 "redesign" 时同样命中变形词 "redesigned" 脉冲高亮
        await tester.pumpWidget(
          MaterialApp(
            theme: buildReadFlowTheme(ReadFlowThemeMode.light),
            home: Scaffold(
              body: InteractiveParagraph(
                paragraph: sentence,
                paragraphIndex: 0,
                textStyle: ReadFlowTypography.readerBodyStyle(
                  color: ReadFlowColors.light.inkPrimary,
                  fontSize: 17,
                  lineHeight: 1.75,
                ),
                collectedWords: const <String>{'redesign'},
                pulseHighlightWord: 'redesign',
                pulseValue: 0.85,
                onWordLongPress: (WordToken _, String _) {},
              ),
            ),
          ),
        );

        final pulsedRichText = tester.widget<RichText>(find.byType(RichText));
        final pulsedChildren = collectLeafSpans(pulsedRichText.text);
        final pulsedSpan = pulsedChildren.firstWhere(
          (TextSpan span) => span.text == 'redesigned',
        );
        expect(pulsedSpan.style?.fontWeight, FontWeight.w600);
        expect(pulsedSpan.style?.backgroundColor, isNotNull);
      },
    );
  });
}
