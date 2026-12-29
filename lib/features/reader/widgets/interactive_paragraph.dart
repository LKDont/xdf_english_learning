import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/db/offline_dictionary.dart';
import '../../../core/utils/word_tokenizer.dart';

/// 阅读器可交互英文段落：支持按词长按取词、已收藏词下划线标识及跳回原文脉冲高亮。
class InteractiveParagraph extends StatefulWidget {
  const InteractiveParagraph({
    super.key,
    required this.paragraph,
    required this.paragraphIndex,
    required this.textStyle,
    required this.collectedWords,
    required this.onWordLongPress,
    this.activeLookupWord,
    this.pulseHighlightWord,
    this.pulseValue = 0.0,
  });

  final String paragraph;
  final int paragraphIndex;
  final TextStyle textStyle;
  final Set<String> collectedWords;
  final void Function(WordToken token, String sentenceContext) onWordLongPress;
  final String? activeLookupWord;
  final String? pulseHighlightWord;
  final double pulseValue;

  @override
  State<InteractiveParagraph> createState() => _InteractiveParagraphState();
}

class _InteractiveParagraphState extends State<InteractiveParagraph> {
  late List<WordToken> _tokens;
  final List<LongPressGestureRecognizer> _recognizers =
      <LongPressGestureRecognizer>[];

  @override
  void initState() {
    super.initState();
    _tokens = WordTokenizer.tokenize(widget.paragraph);
  }

  @override
  void didUpdateWidget(covariant InteractiveParagraph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.paragraph != widget.paragraph) {
      _tokens = WordTokenizer.tokenize(widget.paragraph);
    }
  }

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  bool _matchesCollected(String wordLower) {
    if (widget.collectedWords.isEmpty) {
      return false;
    }
    if (widget.collectedWords.contains(wordLower)) {
      return true;
    }
    for (final candidate in OfflineDictionary.lemmaCandidates(wordLower)) {
      if (widget.collectedWords.contains(candidate)) {
        return true;
      }
    }
    return false;
  }

  bool _matchesTargetWord(String wordLower, String? targetLower) {
    if (targetLower == null || targetLower.isEmpty) {
      return false;
    }
    if (wordLower == targetLower) {
      return true;
    }
    return OfflineDictionary.lemmaCandidates(wordLower).contains(targetLower);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.readFlowColors;
    _disposeRecognizers();

    final normalizedActive = widget.activeLookupWord?.toLowerCase();
    final normalizedPulse = widget.pulseHighlightWord?.toLowerCase();

    final spans = <InlineSpan>[];
    for (final token in _tokens) {
      if (!token.isWord) {
        spans.add(TextSpan(text: token.text, style: widget.textStyle));
        continue;
      }

      final recognizer = LongPressGestureRecognizer()
        ..onLongPress = () {
          final sentence = WordTokenizer.extractSentenceContext(
            widget.paragraph,
            token.startOffset,
          );
          widget.onWordLongPress(token, sentence);
        };
      _recognizers.add(recognizer);

      final wordLower = token.normalizedWord;
      final isCollected = _matchesCollected(wordLower);
      final isActive =
          normalizedActive != null && wordLower == normalizedActive;
      final isPulsing =
          _matchesTargetWord(wordLower, normalizedPulse) &&
          widget.pulseValue > 0.0;

      TextStyle wordStyle = widget.textStyle;
      if (isPulsing) {
        wordStyle = widget.textStyle.copyWith(
          backgroundColor: colors.accent.withValues(
            alpha: 0.16 + 0.34 * widget.pulseValue,
          ),
          color: colors.inkPrimary,
          fontWeight: FontWeight.w600,
        );
      } else if (isActive) {
        wordStyle = widget.textStyle.copyWith(
          backgroundColor: colors.highlightBg,
          color: colors.accent,
          fontWeight: FontWeight.w600,
        );
      } else if (isCollected) {
        wordStyle = widget.textStyle.copyWith(
          backgroundColor: colors.highlightBg.withValues(alpha: 0.7),
          decoration: TextDecoration.underline,
          decorationColor: colors.accent,
          decorationStyle: TextDecorationStyle.dashed,
          decorationThickness: 1.5,
        );
      }

      spans.add(
        TextSpan(text: token.text, style: wordStyle, recognizer: recognizer),
      );
    }

    return Text.rich(TextSpan(children: spans));
  }
}
