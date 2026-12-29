import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/auth/auth_providers.dart';
import 'theme.dart';

/// ReadFlow 主导航壳（IndexedStack + 底部 3 Tab：阅读 / 生词本 / 我的）。
class MainShellPage extends ConsumerStatefulWidget {
  const MainShellPage({super.key});

  @override
  ConsumerState<MainShellPage> createState() => _MainShellPageState();
}

class _MainShellPageState extends ConsumerState<MainShellPage> {
  int _currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;

    return Scaffold(
      body: IndexedStack(
        index: _currentIndex,
        children: const <Widget>[
          _ReadingPlaceholderTab(),
          _VocabularyPlaceholderTab(),
          _ProfileBasicTab(),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          border: Border(top: BorderSide(color: colors.hairline, width: 1)),
        ),
        child: NavigationBar(
          selectedIndex: _currentIndex,
          height: 64,
          backgroundColor: colors.surface,
          indicatorColor: colors.primary.withValues(alpha: 0.10),
          onDestinationSelected: (int index) {
            setState(() {
              _currentIndex = index;
            });
          },
          destinations: <NavigationDestination>[
            NavigationDestination(
              icon: Icon(Icons.menu_book_outlined, color: colors.inkSecondary),
              selectedIcon: Icon(
                Icons.menu_book_rounded,
                color: colors.primary,
              ),
              label: '阅读',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.bookmark_border_rounded,
                color: colors.inkSecondary,
              ),
              selectedIcon: Icon(Icons.bookmark_rounded, color: colors.primary),
              label: '生词本',
            ),
            NavigationDestination(
              icon: Icon(
                Icons.person_outline_rounded,
                color: colors.inkSecondary,
              ),
              selectedIcon: Icon(Icons.person_rounded, color: colors.primary),
              label: '我的',
            ),
          ],
        ),
      ),
    );
  }
}

class _ReadingPlaceholderTab extends StatelessWidget {
  const _ReadingPlaceholderTab();

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return SafeArea(
      child: Center(
        child: Text(
          '发现阅读',
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(color: colors.inkPrimary),
        ),
      ),
    );
  }
}

class _VocabularyPlaceholderTab extends StatelessWidget {
  const _VocabularyPlaceholderTab();

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    return SafeArea(
      child: Padding(
        padding: ReadFlowSpacing.pageHorizontalInsets,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(
                Icons.bookmark_border_rounded,
                size: 40,
                color: colors.inkSecondary,
              ),
              const SizedBox(height: 12),
              Text(
                '生词本',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: colors.inkPrimary),
              ),
              const SizedBox(height: 6),
              Text(
                '阅读时收藏的重点词汇将汇总在这里',
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: colors.inkSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileBasicTab extends ConsumerWidget {
  const _ProfileBasicTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.readFlowColors;
    final user = ref.watch(authControllerProvider).session?.user;
    final nickname = user?.nickname ?? 'Reader';
    final email = user?.email ?? '';
    final initial = nickname.isNotEmpty ? nickname[0].toUpperCase() : 'R';

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(ReadFlowSpacing.pageHorizontal),
        children: <Widget>[
          Text(
            '我的',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: colors.inkPrimary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: colors.primary,
                      shape: BoxShape.circle,
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          nickname,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(color: colors.inkPrimary),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          email,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.inkSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const Key('profile_logout_button'),
            onPressed: () {
              ref.read(authControllerProvider.notifier).logout();
            },
            icon: const Icon(Icons.logout_rounded, size: 18),
            label: const Text('退出登录'),
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFFD64545),
              side: BorderSide(color: colors.hairline),
            ),
          ),
        ],
      ),
    );
  }
}
