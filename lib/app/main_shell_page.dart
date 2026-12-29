import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/animations/interactive_route.dart';
import '../features/articles/article_list_page.dart';
import '../features/profile_debug/profile_page.dart';
import '../features/vocabulary/vocabulary_list_page.dart';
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

    return SecondaryRouteParallax(
      child: Scaffold(
        body: IndexedStack(
          index: _currentIndex,
          children: const <Widget>[
            ArticleListPage(),
            VocabularyListPage(),
            ProfilePage(),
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
                icon: Icon(
                  Icons.menu_book_outlined,
                  color: colors.inkSecondary,
                ),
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
                selectedIcon: Icon(
                  Icons.bookmark_rounded,
                  color: colors.primary,
                ),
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
      ),
    );
  }
}
