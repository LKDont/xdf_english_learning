import 'package:flutter/foundation.dart';

/// ReadFlow 10 类核心埋点事件名常量（严格对齐技术方案 7.1 节）。
abstract final class AnalyticsEventNames {
  static const String appOpen = 'app_open';
  static const String articleListExpose = 'article_list_expose';
  static const String categorySwitch = 'category_switch';
  static const String articleOpen = 'article_open';
  static const String readDuration = 'read_duration';
  static const String wordLookup = 'word_lookup';
  static const String wordCollect = 'word_collect';
  static const String articleFinish = 'article_finish';
  static const String articleShare = 'article_share';
  static const String offlineHit = 'offline_hit';

  static const Set<String> all = <String>{
    appOpen,
    articleListExpose,
    categorySwitch,
    articleOpen,
    readDuration,
    wordLookup,
    wordCollect,
    articleFinish,
    articleShare,
    offlineHit,
  };
}

/// 各埋点事件必填业务参数校验表。
abstract final class AnalyticsEventSchema {
  static const String appVersion = '0.1.0+1';

  static const Map<String, List<String>>
  requiredPayloadKeys = <String, List<String>>{
    AnalyticsEventNames.appOpen: <String>['launch_type'],
    AnalyticsEventNames.articleListExpose: <String>[
      'article_id',
      'position',
      'category',
    ],
    AnalyticsEventNames.categorySwitch: <String>[
      'from_category',
      'to_category',
    ],
    AnalyticsEventNames.articleOpen: <String>[
      'article_id',
      'category',
      'difficulty',
    ],
    AnalyticsEventNames.readDuration: <String>[
      'article_id',
      'duration_sec',
      'scroll_depth',
    ],
    AnalyticsEventNames.wordLookup: <String>['article_id', 'word', 'hit_dict'],
    AnalyticsEventNames.wordCollect: <String>['article_id', 'word', 'action'],
    AnalyticsEventNames.articleFinish: <String>['article_id', 'total_read_sec'],
    AnalyticsEventNames.articleShare: <String>['article_id', 'channel'],
    AnalyticsEventNames.offlineHit: <String>['scene'],
  };

  /// 校验事件名与必填业务参数，返回缺失参数键名列表。
  static List<String> findMissingKeys(
    String eventName,
    Map<String, Object?> payload,
  ) {
    final requiredKeys = requiredPayloadKeys[eventName];
    if (requiredKeys == null) {
      return <String>['unknown_event:$eventName'];
    }
    final missing = <String>[];
    for (final key in requiredKeys) {
      final value = payload[key];
      if (value == null || (value is String && value.trim().isEmpty)) {
        missing.add(key);
      }
    }
    return missing;
  }

  /// 三端零 `dart:io` 平台名称解析（`web` / `android` / `ios` 等）。
  static String resolvePlatform() {
    if (kIsWeb) {
      return 'web';
    }
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }
}

/// 埋点队列各状态实时计数。
class AnalyticsQueueStats {
  const AnalyticsQueueStats({
    required this.pending,
    required this.sending,
    required this.sent,
    required this.failed,
  });

  static const AnalyticsQueueStats empty = AnalyticsQueueStats(
    pending: 0,
    sending: 0,
    sent: 0,
    failed: 0,
  );

  final int pending;
  final int sending;
  final int sent;
  final int failed;

  int get total => pending + sending + sent + failed;
}

/// 最近一次批量上报回执（供调试面板展示）。
class UploadReceipt {
  const UploadReceipt({
    required this.timestampMs,
    required this.batchSize,
    required this.succeeded,
    this.deduplicatedCount = 0,
    this.skippedOffline = false,
    this.errorMessage,
  });

  final int timestampMs;
  final int batchSize;
  final bool succeeded;
  final int deduplicatedCount;
  final bool skippedOffline;
  final String? errorMessage;
}

/// SQL 看板 1：近 7 日每日阅读时长与活跃篇数。
class DailyReadStat {
  const DailyReadStat({
    required this.dateKey,
    required this.date,
    required this.totalSeconds,
    required this.readCount,
    required this.distinctArticles,
  });

  final String dateKey;
  final DateTime date;
  final int totalSeconds;
  final int readCount;
  final int distinctArticles;

  int get totalMinutes => (totalSeconds / 60).round();
}

/// SQL 看板 2：阅读转化漏斗单阶段统计。
class FunnelStepStat {
  const FunnelStepStat({
    required this.stageKey,
    required this.label,
    required this.count,
    required this.conversionRate,
  });

  final String stageKey;
  final String label;
  final int count;
  final double conversionRate;
}

/// SQL 看板 3：分难度完读率与生词收藏密度。
class DifficultyAnalysisStat {
  const DifficultyAnalysisStat({
    required this.difficulty,
    required this.openedArticles,
    required this.finishedArticles,
    required this.avgReadSeconds,
    required this.completionRate,
    required this.totalVocabCount,
    required this.avgVocabPerArticle,
  });

  final String difficulty;
  final int openedArticles;
  final int finishedArticles;
  final double avgReadSeconds;
  final double completionRate;
  final int totalVocabCount;
  final double avgVocabPerArticle;
}
