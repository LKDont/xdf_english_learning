import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// ReadFlow 应用根组件。
class ReadFlowApp extends StatelessWidget {
  const ReadFlowApp({super.key, this.themeMode = ReadFlowThemeMode.light});

  final ReadFlowThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ReadFlow',
      debugShowCheckedModeBanner: false,
      theme: buildReadFlowTheme(themeMode),
      home: const _ReadFlowBootstrapPage(),
    );
  }
}

class _ReadFlowBootstrapPage extends StatelessWidget {
  const _ReadFlowBootstrapPage();

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: ReadFlowSpacing.pageHorizontalInsets,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: ReadFlowRadius.controlBorderRadius,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          'R',
                          style: ReadFlowTypography.readerTitleStyle(
                            color: Colors.white,
                            fontSize: 22,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'ReadFlow',
                        style: ReadFlowTypography.readerTitleStyle(
                          color: colors.inkPrimary,
                          fontSize: 26,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '英语精读 · 每天进步一点',
                        style: textTheme.bodyMedium?.copyWith(
                          color: colors.inkSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Divider(color: colors.hairline),
                      const SizedBox(height: 12),
                      Text(
                        'A calm editorial space for focused English reading.',
                        style: ReadFlowTypography.readerBodyStyle(
                          color: colors.inkPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
