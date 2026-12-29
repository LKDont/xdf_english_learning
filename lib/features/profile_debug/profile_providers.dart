import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/db/database_providers.dart';
import '../auth/auth_providers.dart';

/// 「我的」页面阅读总览与离线存储聚合指标。
class ProfileOverviewStats {
  const ProfileOverviewStats({
    required this.completedArticlesCount,
    required this.totalReadSeconds,
    required this.vocabCount,
    required this.cachedArticlesCount,
    required this.pendingSyncCount,
  });

  static const ProfileOverviewStats empty = ProfileOverviewStats(
    completedArticlesCount: 0,
    totalReadSeconds: 0,
    vocabCount: 0,
    cachedArticlesCount: 0,
    pendingSyncCount: 0,
  );

  final int completedArticlesCount;
  final int totalReadSeconds;
  final int vocabCount;
  final int cachedArticlesCount;
  final int pendingSyncCount;

  /// 将累计阅读秒数格式化为紧凑指标文本（如 `4.5 h` / `18 m` / `0 m`）。
  String get formattedDuration {
    if (totalReadSeconds >= 3600) {
      final hours = totalReadSeconds / 3600.0;
      return '${hours.toStringAsFixed(1)} h';
    }
    final minutes = (totalReadSeconds / 60.0).round();
    return '$minutes m';
  }
}

/// 实时订阅当前用户在本地 SQLite 中的阅读统计与离线缓存/同步状态。
final StreamProvider<ProfileOverviewStats> profileOverviewStatsProvider =
    StreamProvider<ProfileOverviewStats>((Ref ref) {
      final db = ref.watch(appDatabaseProvider);
      final userId = ref.watch(authControllerProvider).session?.user.id ?? '';
      if (userId.isEmpty) {
        return Stream<ProfileOverviewStats>.value(ProfileOverviewStats.empty);
      }

      return db
          .customSelect(
            '''
            SELECT
              (SELECT COUNT(*) FROM reading_progress
                WHERE user_id = ? AND is_completed = 1) AS completed_cnt,
              (SELECT COALESCE(SUM(total_read_seconds), 0) FROM reading_progress
                WHERE user_id = ?) AS total_seconds,
              (SELECT COUNT(*) FROM vocabulary
                WHERE user_id = ? AND deleted_at IS NULL) AS vocab_cnt,
              (SELECT COUNT(*) FROM articles
                WHERE is_cached = 1) AS cached_cnt,
              (SELECT COUNT(*) FROM sync_outbox
                WHERE user_id = ? AND status = 'pending') AS pending_sync_cnt
            ''',
            variables: <Variable<Object>>[
              Variable.withString(userId),
              Variable.withString(userId),
              Variable.withString(userId),
              Variable.withString(userId),
            ],
            readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
              db.readingProgress,
              db.vocabulary,
              db.articles,
              db.syncOutbox,
            },
          )
          .watchSingle()
          .map(
            (QueryRow row) => ProfileOverviewStats(
              completedArticlesCount: row.read<int>('completed_cnt'),
              totalReadSeconds: row.read<int>('total_seconds'),
              vocabCount: row.read<int>('vocab_cnt'),
              cachedArticlesCount: row.read<int>('cached_cnt'),
              pendingSyncCount: row.read<int>('pending_sync_cnt'),
            ),
          );
    });
