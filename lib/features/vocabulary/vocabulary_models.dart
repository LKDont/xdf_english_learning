import '../../core/db/app_database.dart';
import '../articles/article_models.dart';

/// 生词本视图模型（关联来源文章元信息）。
class VocabularyItem {
  const VocabularyItem({
    required this.record,
    required this.articleTitle,
    required this.articleCategory,
    required this.articleDifficulty,
  });

  final VocabularyRecord record;
  final String articleTitle;
  final String articleCategory;
  final String articleDifficulty;

  String get word => record.word;
  String get normalizedWord => record.normalizedWord;
  String get phonetic => record.phonetic;
  String get meaning => record.meaning;
  String get sentenceContext => record.sentenceContext;
  String get articleId => record.articleId;
  int get paragraphIdx => record.paragraphIdx;

  String get categoryLabel => ArticleCategoryOption.labelOf(articleCategory);

  /// 从合并释义字符串（如 `adj. 有韧性的`）解析词性徽章文本。
  String get partOfSpeech {
    final match = RegExp(r'^([a-zA-Z./]+\.)\s+')
        .firstMatch(record.meaning.trim());
    return match?.group(1) ?? 'word';
  }

  /// 去除前缀词性后的纯释义正文。
  String get meaningBody {
    final trimmed = record.meaning.trim();
    final match = RegExp(r'^([a-zA-Z./]+\.)\s+').firstMatch(trimmed);
    if (match == null) {
      return trimmed;
    }
    return trimmed.substring(match.end).trim();
  }
}

/// 格式化生词收藏时间标签（如 `收藏于 今天` / `收藏于 昨天` / `收藏于 12月29日`）。
String formatCollectedDateLabel(int timestampMs, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final today = DateTime(current.year, current.month, current.day);
  final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  final targetDay = DateTime(dt.year, dt.month, dt.day);
  final diffDays = today.difference(targetDay).inDays;

  if (diffDays == 0) {
    return '收藏于 今天';
  }
  if (diffDays == 1) {
    return '收藏于 昨天';
  }
  return '收藏于 ${dt.month}月${dt.day}日';
}
