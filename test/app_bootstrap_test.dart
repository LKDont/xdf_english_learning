import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xdf_english_learning/app/app.dart';
import 'package:xdf_english_learning/app/desktop_web_frame.dart';
import 'package:xdf_english_learning/app/theme.dart';
import 'package:xdf_english_learning/core/animations/anim_constants.dart';
import 'package:xdf_english_learning/features/auth/auth_providers.dart';

class _StubUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthState.unauthenticated();
}

void main() {
  group('ReadFlow bootstrap & themes', () {
    testWidgets('renders ReadFlowApp with ProviderScope in light mode', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              _StubUnauthenticatedController.new,
            ),
          ],
          child: const ReadFlowApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('ReadFlow'), findsOneWidget);
      expect(find.text('英语精读 · 每天进步一点'), findsOneWidget);

      final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
      final context = tester.element(find.byType(Scaffold));
      expect(scaffold.backgroundColor, isNull);
      expect(
        Theme.of(context).scaffoldBackgroundColor,
        const Color(0xFFFAF8F5),
      );
      expect(context.readFlowColors, ReadFlowColors.light);
    });

    testWidgets('renders sepia and dark theme modes with exact design tokens', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              _StubUnauthenticatedController.new,
            ),
          ],
          child: const ReadFlowApp(themeMode: ReadFlowThemeMode.sepia),
        ),
      );
      await tester.pumpAndSettle();
      var context = tester.element(find.byType(Scaffold));
      expect(context.readFlowColors, ReadFlowColors.sepia);
      expect(
        Theme.of(context).scaffoldBackgroundColor,
        const Color(0xFFF6F1E3),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              _StubUnauthenticatedController.new,
            ),
          ],
          child: const ReadFlowApp(themeMode: ReadFlowThemeMode.dark),
        ),
      );
      await tester.pumpAndSettle();
      context = tester.element(find.byType(Scaffold));
      expect(context.readFlowColors, ReadFlowColors.dark);
      expect(
        Theme.of(context).scaffoldBackgroundColor,
        const Color(0xFF15171C),
      );
      expect(Theme.of(context).brightness, Brightness.dark);
    });

    test(
      'verifies all 9 color tokens across light, sepia, and dark themes',
      () {
        // Light
        expect(ReadFlowColors.light.primary, const Color(0xFF1E3A5F));
        expect(ReadFlowColors.light.accent, const Color(0xFFE8833A));
        expect(ReadFlowColors.light.success, const Color(0xFF2E9E76));
        expect(ReadFlowColors.light.canvas, const Color(0xFFFAF8F5));
        expect(ReadFlowColors.light.surface, const Color(0xFFFFFFFF));
        expect(ReadFlowColors.light.inkPrimary, const Color(0xFF1A202C));
        expect(ReadFlowColors.light.inkSecondary, const Color(0xFF64748B));
        expect(ReadFlowColors.light.hairline, const Color(0xFFEAECEF));
        expect(ReadFlowColors.light.highlightBg, const Color(0xFFFDE4CE));

        // Sepia
        expect(ReadFlowColors.sepia.primary, const Color(0xFF1E3A5F));
        expect(ReadFlowColors.sepia.accent, const Color(0xFFE8833A));
        expect(ReadFlowColors.sepia.success, const Color(0xFF2E9E76));
        expect(ReadFlowColors.sepia.canvas, const Color(0xFFF6F1E3));
        expect(ReadFlowColors.sepia.surface, const Color(0xFFFFFDF8));
        expect(ReadFlowColors.sepia.inkPrimary, const Color(0xFF2D2822));
        expect(ReadFlowColors.sepia.inkSecondary, const Color(0xFF7A6F61));
        expect(ReadFlowColors.sepia.hairline, const Color(0xFFE6DEC8));
        expect(ReadFlowColors.sepia.highlightBg, const Color(0xFFFDE4CE));

        // Dark
        expect(ReadFlowColors.dark.primary, const Color(0xFF5B8DEF));
        expect(ReadFlowColors.dark.accent, const Color(0xFFF0944D));
        expect(ReadFlowColors.dark.success, const Color(0xFF3FB98C));
        expect(ReadFlowColors.dark.canvas, const Color(0xFF15171C));
        expect(ReadFlowColors.dark.surface, const Color(0xFF1F232B));
        expect(ReadFlowColors.dark.inkPrimary, const Color(0xFFE2E6ED));
        expect(ReadFlowColors.dark.inkSecondary, const Color(0xFF94A3B8));
        expect(ReadFlowColors.dark.hairline, const Color(0xFF2B303B));
        expect(ReadFlowColors.dark.highlightBg, const Color(0xFF3A2A1E));
      },
    );

    test('verifies typography, layout tokens, and animation constants', () {
      expect(ReadFlowSpacing.pageHorizontal, 16.0);
      expect(ReadFlowSpacing.cardPadding, 14.0);
      expect(ReadFlowSpacing.cardGap, 12.0);
      expect(ReadFlowRadius.card, 16.0);
      expect(ReadFlowRadius.bottomSheetTop, 24.0);
      expect(ReadFlowRadius.control, 12.0);
      expect(ReadFlowRadius.chip, 20.0);
      expect(ReadFlowTypography.readerFontSizes, const <double>[
        15.0,
        17.0,
        19.0,
        21.0,
      ]);
      expect(ReadFlowTypography.readerLineHeights, const <double>[
        1.5,
        1.75,
        2.0,
      ]);

      final tabular = ReadFlowTypography.tabularFigures(const TextStyle());
      expect(
        tabular.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );

      expect(
        AnimConstants.routeTransitionDuration,
        const Duration(milliseconds: 320),
      );
      expect(
        AnimConstants.routeReverseTransitionDuration,
        const Duration(milliseconds: 280),
      );
      expect(AnimConstants.dragCancelSpring.mass, 1);
      expect(AnimConstants.dragCancelSpring.stiffness, 320);
      expect(AnimConstants.dragCancelSpring.damping, 28);
      expect(AnimConstants.dragDismissProgressThreshold, 0.30);
      expect(AnimConstants.dragDismissVelocityThreshold, 800.0);
      expect(AnimConstants.staggerStepDelay, const Duration(milliseconds: 45));
      expect(
        AnimConstants.staggerItemDuration,
        const Duration(milliseconds: 280),
      );
      expect(AnimConstants.staggerMaxFirstScreenCount, 6);
      expect(AnimConstants.articleBodyEnterInterval.begin, 0.35);
      expect(AnimConstants.articleBodyEnterInterval.end, 1.0);
      expect(AnimConstants.progressDuration, const Duration(milliseconds: 240));
      expect(
        AnimConstants.celebrationTotalDuration,
        const Duration(milliseconds: 1200),
      );
      expect(
        AnimConstants.bookmarkBounceDuration,
        const Duration(milliseconds: 340),
      );
      expect(
        AnimConstants.tabIndicatorDuration,
        const Duration(milliseconds: 260),
      );
      expect(AnimConstants.shimmerPeriod, const Duration(milliseconds: 1400));
    });

    testWidgets(
      'constrains desktop web viewport width to 430px and stays full-width on mobile viewports',
      (WidgetTester tester) async {
        tester.view.devicePixelRatio = 1.0;
        tester.view.physicalSize = const Size(1280, 800);
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                _StubUnauthenticatedController.new,
              ),
            ],
            child: const ReadFlowApp(enableDesktopWebFrame: true),
          ),
        );
        await tester.pumpAndSettle();

        final frameFinder = find.byKey(
          DesktopWebViewportFrame.viewportContainerKey,
        );
        expect(frameFinder, findsOneWidget);
        expect(
          tester.getSize(frameFinder).width,
          DesktopWebViewportFrame.defaultMaxWidth,
        );
        expect(
          tester.getTopLeft(frameFinder).dx,
          (1280 - DesktopWebViewportFrame.defaultMaxWidth) / 2,
        );

        final scaffoldContext = tester.element(find.byType(Scaffold));
        expect(
          MediaQuery.sizeOf(scaffoldContext).width,
          DesktopWebViewportFrame.defaultMaxWidth,
        );

        // 缩小窗口至移动端宽度后自动铺满且不卸载页面
        tester.view.physicalSize = const Size(390, 844);
        await tester.pumpAndSettle();

        expect(tester.getSize(frameFinder).width, 390.0);
        expect(tester.getTopLeft(frameFinder).dx, 0.0);
        final narrowContext = tester.element(find.byType(Scaffold));
        expect(MediaQuery.sizeOf(narrowContext).width, 390.0);
      },
    );
  });
}
