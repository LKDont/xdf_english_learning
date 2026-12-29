import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/db/offline_dictionary.dart';
import '../../articles/article_models.dart';

/// 长按取词极简释义底卡（严格对齐 `03_article_reader_all_states.jpg` 左下角：
/// 右上角单个收藏图标按钮，无底部冗余按钮，无进度条）。
class WordLookupSheet extends StatefulWidget {
  const WordLookupSheet({
    super.key,
    required this.displayWord,
    required this.normalizedWord,
    required this.entry,
    required this.sentenceContext,
    required this.initiallyCollected,
    required this.onToggleCollect,
  });

  final String displayWord;
  final String normalizedWord;
  final DictionaryEntry entry;
  final String sentenceContext;
  final bool initiallyCollected;
  final Future<bool> Function(bool nextCollected) onToggleCollect;

  @override
  State<WordLookupSheet> createState() => _WordLookupSheetState();
}

class _WordLookupSheetState extends State<WordLookupSheet> {
  late bool _isCollected = widget.initiallyCollected;
  bool _isBusy = false;

  Future<void> _toggle() async {
    if (_isBusy) {
      return;
    }
    setState(() {
      _isBusy = true;
    });
    final target = !_isCollected;
    try {
      final updated = await widget.onToggleCollect(target);
      if (mounted) {
        setState(() {
          _isCollected = updated;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _isBusy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    final exampleText = widget.sentenceContext.trim().isNotEmpty
        ? widget.sentenceContext.trim()
        : widget.entry.example.trim();
    final phoneticLine = <String>[
      if (widget.entry.phonetic.isNotEmpty) widget.entry.phonetic,
      if (widget.entry.partOfSpeech.isNotEmpty) widget.entry.partOfSpeech,
    ].join('  ');

    return Container(
      key: const Key('word_lookup_sheet'),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: ReadFlowRadius.bottomSheetBorderRadius,
        border: Border(top: BorderSide(color: colors.hairline, width: 1)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 16, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colors.hairline,
                    borderRadius: const BorderRadius.all(Radius.circular(2)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  Expanded(
                    child: Text(
                      widget.entry.hitDict
                          ? widget.entry.word
                          : widget.displayWord,
                      key: const Key('word_lookup_title'),
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w700,
                        color: colors.inkPrimary,
                        letterSpacing: -0.2,
                      ),
                    ),
                  ),
                  // 单个收藏/取消收藏图标按钮（M5 在此处升级 BounceBookmarkButton 形变弹跳微交互）
                  IconButton(
                    key: const Key('word_lookup_bookmark_button'),
                    tooltip: _isCollected ? '取消收藏' : '收藏到生词本',
                    onPressed: _isBusy ? null : _toggle,
                    icon: Icon(
                      _isCollected
                          ? Icons.bookmark_rounded
                          : Icons.bookmark_border_rounded,
                      size: 26,
                      color: _isCollected ? colors.accent : colors.inkSecondary,
                    ),
                  ),
                ],
              ),
              if (phoneticLine.isNotEmpty) ...<Widget>[
                const SizedBox(height: 2),
                Text(
                  phoneticLine,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: colors.inkSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Text(
                widget.entry.meaningZh,
                style: TextStyle(
                  fontSize: 15.5,
                  height: 1.45,
                  color: colors.inkPrimary,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (exampleText.isNotEmpty) ...<Widget>[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colors.canvas,
                    borderRadius: ReadFlowRadius.controlBorderRadius,
                    border: Border.all(color: colors.hairline, width: 1),
                  ),
                  child: Text.rich(
                    TextSpan(
                      children: buildHighlightedTextSpans(
                        text: exampleText,
                        query: widget.displayWord,
                        baseStyle: ReadFlowTypography.readerBodyStyle(
                          color: colors.inkPrimary,
                          fontSize: 14,
                          lineHeight: 1.5,
                        ),
                        highlightBg: colors.highlightBg,
                        highlightInk: colors.inkPrimary,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
