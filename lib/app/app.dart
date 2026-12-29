import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_providers.dart';
import '../features/auth/login_page.dart';
import '../features/auth/widgets/readflow_brand_logo.dart';
import 'main_shell_page.dart';
import 'theme.dart';

/// ReadFlow 应用根组件：接入冷启动鉴权恢复与主导航路由切换。
class ReadFlowApp extends ConsumerWidget {
  const ReadFlowApp({super.key, this.themeMode = ReadFlowThemeMode.light});

  final ReadFlowThemeMode themeMode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);

    final Widget home = switch (authState.status) {
      AuthStatus.initializing => const _ReadFlowLoadingPage(),
      AuthStatus.unauthenticated => const LoginPage(),
      AuthStatus.authenticated => const MainShellPage(),
    };

    return MaterialApp(
      title: 'ReadFlow',
      debugShowCheckedModeBanner: false,
      theme: buildReadFlowTheme(themeMode),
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
