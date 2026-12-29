import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/animations/celebration_overlay.dart';
import '../reader_models.dart';

/// 完读庆祝对话框操作枚举。
enum CompletionDialogAction { readNext, finishAndBack, stayOnPage }

/// 文末「阅读完成」打卡庆祝对话框（内置 1200ms 三段式自绘卡片弹出 + PathMetric 一笔画勾 + 28 颗礼花抛洒）。
class CompletionCelebrationDialog extends StatelessWidget {
  const CompletionCelebrationDialog({super.key, required this.summary});

  final CompletionSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final hasNext = summary.nextArticleId != null;

    return CelebrationDialogMotion(
      childBuilder: (BuildContext context, Widget celebrationBadge) {
        return Dialog(
          backgroundColor: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: ReadFlowRadius.cardBorderRadius,
            side: BorderSide(color: colors.hairline, width: 1),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(child: celebrationBadge),
                  const SizedBox(height: 8),
                  Text(
                    '太棒了！完成精读',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: colors.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: _SummaryMetric(
                          value: formatReadDurationZh(
                            summary.sessionReadSeconds > 0
                                ? summary.sessionReadSeconds
                                : summary.totalReadSeconds,
                          ),
                          label: '阅读时长',
                          colors: colors,
                        ),
                      ),
                      Container(width: 1, height: 32, color: colors.hairline),
                      Expanded(
                        child: _SummaryMetric(
                          value: '${summary.articleVocabCount}个',
                          label: '生词收藏',
                          colors: colors,
                        ),
                      ),
                      Container(width: 1, height: 32, color: colors.hairline),
                      Expanded(
                        child: _SummaryMetric(
                          value: '${summary.streakDays}天',
                          label: '连续打卡',
                          colors: colors,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  if (hasNext) ...<Widget>[
                    FilledButton(
                      key: const Key('celebration_read_next_button'),
                      onPressed: () =>
                          Navigator.of(context)
                              .pop(CompletionDialogAction.readNext),
                      child: const Text('阅读下一篇'),
                    ),
                    const SizedBox(height: 10),
                  ],
                  OutlinedButton(
                    key: const Key('celebration_finish_back_button'),
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(CompletionDialogAction.finishAndBack),
                    child: const Text('完成并返回'),
                  ),
                  const SizedBox(height: 6),
                  TextButton(
                    key: const Key('celebration_stay_button'),
                    onPressed: () =>
                        Navigator.of(context)
                            .pop(CompletionDialogAction.stayOnPage),
                    style: TextButton.styleFrom(
                      foregroundColor: colors.inkSecondary,
                    ),
                    child: const Text('留在本页'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.value,
    required this.label,
    required this.colors,
  });

  final String value;
  final String label;
  final ReadFlowColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: ReadFlowTypography.tabularFigures(
            TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: colors.inkPrimary,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(label, style: TextStyle(fontSize: 12, color: colors.inkSecondary)),
      ],
    );
  }
}
