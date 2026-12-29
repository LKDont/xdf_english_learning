import '../../app/theme.dart';
import '../../core/db/app_database.dart';

/// 阅读器排版偏好模型（字号 4 档、行距 3 档、主题 3 套）。
class ReaderSettings {
  const ReaderSettings({
    this.fontSize = ReadFlowTypography.defaultReaderFontSize,
    this.lineHeight = ReadFlowTypography.defaultReaderLineHeight,
    this.themeMode = ReadFlowThemeMode.light,
  });

  final double fontSize;
  final double lineHeight;
  final ReadFlowThemeMode themeMode;

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    ReadFlowThemeMode? themeMode,
  }) {
    return ReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      themeMode: themeMode ?? this.themeMode,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is ReaderSettings &&
        other.fontSize == fontSize &&
        other.lineHeight == lineHeight &&
        other.themeMode == themeMode;
  }

  @override
  int get hashCode => Object.hash(fontSize, lineHeight, themeMode);
}

/// 文章详情加载状态。
enum ArticleLoadStatus {
  readyFromCache,
  readyFromRemote,
  offlineUncached,
  notFound,
}

/// 阅读器加载结果载荷。
class ReaderArticlePayload {
  const ReaderArticlePayload({
    required this.status,
    this.article,
    this.progress,
    this.prevArticleId,
    this.nextArticleId,
    this.offlineMessage,
  });

  final ArticleLoadStatus status;
  final ArticleRecord? article;
  final ReadingProgressRecord? progress;
  final String? prevArticleId;
  final String? nextArticleId;
  final String? offlineMessage;

  bool get isReady =>
      (status == ArticleLoadStatus.readyFromCache ||
          status == ArticleLoadStatus.readyFromRemote) &&
      article != null;
}

/// 完读打卡汇总数据（用于完读庆祝弹窗展示）。
class CompletionSummary {
  const CompletionSummary({
    required this.sessionReadSeconds,
    required this.totalReadSeconds,
    required this.articleVocabCount,
    required this.streakDays,
    required this.isFirstCompletion,
    this.nextArticleId,
  });

  final int sessionReadSeconds;
  final int totalReadSeconds;
  final int articleVocabCount;
  final int streakDays;
  final bool isFirstCompletion;
  final String? nextArticleId;
}

/// 根据完读时间戳列表按本地日期去重计算连续打卡天数。
int calculateStreakDays(List<int> completedAtTimestamps, {DateTime? now}) {
  if (completedAtTimestamps.isEmpty) {
    return 0;
  }

  final uniqueDays = <DateTime>{};
  for (final ts in completedAtTimestamps) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ts);
    uniqueDays.add(DateTime(dt.year, dt.month, dt.day));
  }

  final reference = now ?? DateTime.now();
  final today = DateTime(reference.year, reference.month, reference.day);
  final yesterday = today.subtract(const Duration(days: 1));

  DateTime cursor;
  if (uniqueDays.contains(today)) {
    cursor = today;
  } else if (uniqueDays.contains(yesterday)) {
    cursor = yesterday;
  } else {
    return 0;
  }

  var streak = 0;
  while (uniqueDays.contains(cursor)) {
    streak++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return streak;
}

/// 格式化阅读时长为中文简明文案（如 `45秒`、`6分24秒`、`1小时5分`）。
String formatReadDurationZh(int totalSeconds) {
  final safeSeconds = totalSeconds < 0 ? 0 : totalSeconds;
  if (safeSeconds < 60) {
    return '$safeSeconds秒';
  }
  final hours = safeSeconds ~/ 3600;
  final minutes = (safeSeconds % 3600) ~/ 60;
  final seconds = safeSeconds % 60;
  if (hours > 0) {
    return minutes > 0 ? '$hours小时$minutes分' : '$hours小时';
  }
  return seconds > 0 ? '$minutes分$seconds秒' : '$minutes分钟';
}
