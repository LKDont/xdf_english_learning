import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../reader_models.dart';

/// 完读庆祝对话框操作枚举。
enum CompletionDialogAction { readNext, finishAndBack, stayOnPage }

/// 文末「阅读完成」打卡庆祝对话框（M5 将在此组件中升级三段式自绘礼花与一笔勾画动效）。
class CompletionCelebrationDialog extends StatelessWidget {
  const CompletionCelebrationDialog({super.key, required this.summary});

  final CompletionSummary summary;

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final hasNext = summary.nextArticleId != null;

    return Dialog(
      backgroundColor: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: ReadFlowRadius.cardBorderRadius,
        side: BorderSide(color: colors.hairline, width: 1),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: SizedBox(
                  width: 96,
                  height: 76,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      // 低饱和纯色几何点缀（零渐变，M5 替换为重力抛洒粒子动效）
                      Positioned(
                        top: 6,
                        left: 10,
                        child: _ConfettiDot(color: colors.accent, size: 7),
                      ),
                      Positioned(
                        top: 10,
                        right: 12,
                        child: _ConfettiDot(color: colors.primary, size: 6),
                      ),
                      Positioned(
                        bottom: 10,
                        left: 16,
                        child: _ConfettiDot(color: colors.success, size: 6),
                      ),
                      Positioned(
                        bottom: 8,
                        right: 10,
                        child: _ConfettiDot(color: colors.accent, size: 8),
                      ),
                      Container(
                        width: 62,
                        height: 62,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.success.withValues(alpha: 0.10),
                          border: Border.all(color: colors.success, width: 3),
                        ),
                        child: Icon(
                          Icons.check_rounded,
                          size: 32,
                          color: colors.success,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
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

class _ConfettiDot extends StatelessWidget {
  const _ConfettiDot({required this.color, required this.size});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
