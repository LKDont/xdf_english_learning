/// 英文段落分词 Token（保留原样显示文本与归一化词元）。
class WordToken {
  const WordToken({
    required this.text,
    required this.normalizedWord,
    required this.isWord,
    required this.startOffset,
    required this.endOffset,
  });

  /// 原始文本片段（单词、标点或空白）。
  final String text;

  /// 归一化后的小写英文词元（非单词 Token 为空字符串）。
  final String normalizedWord;

  /// 是否为可长按查词的英文单词。
  final bool isWord;

  /// 在所属段落中的起始字符偏移（含）。
  final int startOffset;

  /// 在所属段落中的结束字符偏移（不含）。
  final int endOffset;
}

/// 英文正文按词分词与所在完整句提取工具。
abstract final class WordTokenizer {
  static final RegExp _wordPattern = RegExp(r"[A-Za-z]+(?:['’-][A-Za-z]+)*");

  /// 将英文段落拆分为有序 [WordToken] 列表，拼接所有 `token.text` 可无损还原原文。
  static List<WordToken> tokenize(String paragraph) {
    if (paragraph.isEmpty) {
      return const <WordToken>[];
    }

    final tokens = <WordToken>[];
    var cursor = 0;

    for (final match in _wordPattern.allMatches(paragraph)) {
      if (match.start > cursor) {
        tokens.add(
          WordToken(
            text: paragraph.substring(cursor, match.start),
            normalizedWord: '',
            isWord: false,
            startOffset: cursor,
            endOffset: match.start,
          ),
        );
      }
      final rawWord = match.group(0)!;
      tokens.add(
        WordToken(
          text: rawWord,
          normalizedWord: normalize(rawWord),
          isWord: true,
          startOffset: match.start,
          endOffset: match.end,
        ),
      );
      cursor = match.end;
    }

    if (cursor < paragraph.length) {
      tokens.add(
        WordToken(
          text: paragraph.substring(cursor),
          normalizedWord: '',
          isWord: false,
          startOffset: cursor,
          endOffset: paragraph.length,
        ),
      );
    }

    return tokens;
  }

  /// 归一化英文单词（转小写、去除首尾非字母及所有格 `'s`/`’s`）。
  static String normalize(String rawWord) {
    var value = rawWord.trim().toLowerCase();
    if (value.endsWith("'s") || value.endsWith('’s')) {
      value = value.substring(0, value.length - 2);
    }
    return value.replaceAll(RegExp(r'^[^a-z]+|[^a-z]+$'), '');
  }

  /// 根据目标词在段落中的起始偏移量，精确提取该词所在的完整英文句子。
  static String extractSentenceContext(String paragraph, int startOffset) {
    if (paragraph.trim().isEmpty) {
      return '';
    }
    final clampedOffset = startOffset.clamp(0, paragraph.length - 1);

    var sentenceStart = 0;
    for (var i = clampedOffset - 1; i >= 0; i--) {
      final ch = paragraph[i];
      if (_isSentenceTerminator(ch)) {
        sentenceStart = i + 1;
        break;
      }
    }

    var sentenceEnd = paragraph.length;
    for (var i = clampedOffset; i < paragraph.length; i++) {
      final ch = paragraph[i];
      if (_isSentenceTerminator(ch)) {
        sentenceEnd = i + 1;
        // 吸收紧随句号后的闭合引号
        while (sentenceEnd < paragraph.length &&
            (paragraph[sentenceEnd] == '"' ||
                paragraph[sentenceEnd] == '”' ||
                paragraph[sentenceEnd] == "'")) {
          sentenceEnd++;
        }
        break;
      }
    }

    return paragraph.substring(sentenceStart, sentenceEnd).trim();
  }

  static bool _isSentenceTerminator(String ch) {
    return ch == '.' || ch == '!' || ch == '?' || ch == '\n';
  }
}
