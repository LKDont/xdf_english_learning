import 'package:drift/drift.dart';

import '../db/app_database.dart';
import 'analytics_models.dart';

/// 本地 SQLite 埋点分析查询引擎（严格执行技术方案 7.4 节 3 条真实分析 SQL）。
class AnalyticsQueries {
  AnalyticsQueries({required this.db, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AppDatabase db;
  final DateTime Function() _clock;

  /// SQL 1：近 7 日阅读时长与活跃篇数分布（自动补全连续 7 日本地日期桶）。
  Future<List<DailyReadStat>> queryLast7DaysReading() async {
    final now = _clock();
    final today = DateTime(now.year, now.month, now.day);
    final windowStart = today.subtract(const Duration(days: 6));
    final windowStartMs = windowStart.millisecondsSinceEpoch;

    final rows = await db
        .customSelect(
          '''
          SELECT
            strftime('%Y-%m-%d', ts / 1000, 'unixepoch', 'localtime') AS day_key,
            COALESCE(SUM(CAST(json_extract(payload_json, '\$.duration_sec') AS INTEGER)), 0) AS total_seconds,
            COUNT(*) AS read_count,
            COUNT(DISTINCT json_extract(payload_json, '\$.article_id')) AS distinct_articles
          FROM analytics_events
          WHERE event_name = 'read_duration'
            AND ts >= ?
          GROUP BY day_key
          ORDER BY day_key ASC
          ''',
          variables: <Variable<Object>>[Variable.withInt(windowStartMs)],
        )
        .get();

    final byDay = <String, QueryRow>{
      for (final row in rows) row.read<String>('day_key'): row,
    };

    return List<DailyReadStat>.generate(7, (int offset) {
      final date = windowStart.add(Duration(days: offset));
      final key = _formatDateKey(date);
      final row = byDay[key];
      return DailyReadStat(
        dateKey: key,
        date: date,
        totalSeconds: row?.read<int>('total_seconds') ?? 0,
        readCount: row?.read<int>('read_count') ?? 0,
        distinctArticles: row?.read<int>('distinct_articles') ?? 0,
      );
    }, growable: false);
  }

  /// SQL 2：阅读转化漏斗（列表曝光 → 文章打开 → 阅读过半 ≥ 50% → 完成精读）。
  Future<List<FunnelStepStat>> queryReadingFunnel() async {
    final row = await db.customSelect('''
          SELECT
            COUNT(DISTINCT CASE
              WHEN event_name = 'article_list_expose'
              THEN json_extract(payload_json, '\$.article_id')
            END) AS exposed_cnt,
            COUNT(DISTINCT CASE
              WHEN event_name = 'article_open'
              THEN json_extract(payload_json, '\$.article_id')
            END) AS opened_cnt,
            COUNT(DISTINCT CASE
              WHEN event_name = 'read_duration'
               AND CAST(json_extract(payload_json, '\$.scroll_depth') AS REAL) >= 0.5
              THEN json_extract(payload_json, '\$.article_id')
            END) AS half_read_cnt,
            COUNT(DISTINCT CASE
              WHEN event_name = 'article_finish'
              THEN json_extract(payload_json, '\$.article_id')
            END) AS finished_cnt
          FROM analytics_events
          WHERE event_name IN (
            'article_list_expose',
            'article_open',
            'read_duration',
            'article_finish'
          )
          ''').getSingle();

    final exposed = row.read<int>('exposed_cnt');
    final opened = row.read<int>('opened_cnt');
    final halfRead = row.read<int>('half_read_cnt');
    final finished = row.read<int>('finished_cnt');

    final base = exposed > 0
        ? exposed
        : (opened > 0 ? opened : (halfRead > 0 ? halfRead : finished));
    double rateOf(int count) =>
        base <= 0 ? 0.0 : (count / base).clamp(0.0, 1.0);

    return <FunnelStepStat>[
      FunnelStepStat(
        stageKey: 'expose',
        label: '列表曝光',
        count: exposed,
        conversionRate: exposed > 0 ? 1.0 : 0.0,
      ),
      FunnelStepStat(
        stageKey: 'open',
        label: '文章打开',
        count: opened,
        conversionRate: rateOf(opened),
      ),
      FunnelStepStat(
        stageKey: 'half_read',
        label: '阅读过半',
        count: halfRead,
        conversionRate: rateOf(halfRead),
      ),
      FunnelStepStat(
        stageKey: 'finish',
        label: '完成精读',
        count: finished,
        conversionRate: rateOf(finished),
      ),
    ];
  }

  /// SQL 3：分难度（A2 / B1 / B2 / C1）平均阅读时长、完读率与篇均生词收藏密度。
  Future<List<DifficultyAnalysisStat>> queryDifficultyStats() async {
    final rows = await db.customSelect('''
          WITH opened AS (
            SELECT DISTINCT
              a.difficulty AS difficulty,
              a.id AS article_id
            FROM analytics_events e
            INNER JOIN articles a
              ON a.id = json_extract(e.payload_json, '\$.article_id')
            WHERE e.event_name IN ('article_open', 'read_duration', 'article_finish')
          ),
          duration_agg AS (
            SELECT
              a.difficulty AS difficulty,
              AVG(CAST(json_extract(e.payload_json, '\$.duration_sec') AS REAL)) AS avg_read_sec
            FROM analytics_events e
            INNER JOIN articles a
              ON a.id = json_extract(e.payload_json, '\$.article_id')
            WHERE e.event_name = 'read_duration'
            GROUP BY a.difficulty
          ),
          finish_agg AS (
            SELECT
              a.difficulty AS difficulty,
              COUNT(DISTINCT a.id) AS finished_articles
            FROM analytics_events e
            INNER JOIN articles a
              ON a.id = json_extract(e.payload_json, '\$.article_id')
            WHERE e.event_name = 'article_finish'
            GROUP BY a.difficulty
          ),
          vocab_agg AS (
            SELECT
              a.difficulty AS difficulty,
              COUNT(*) AS collect_count
            FROM analytics_events e
            INNER JOIN articles a
              ON a.id = json_extract(e.payload_json, '\$.article_id')
            WHERE e.event_name = 'word_collect'
              AND json_extract(e.payload_json, '\$.action') = 'add'
            GROUP BY a.difficulty
          )
          SELECT
            d.difficulty AS difficulty,
            COALESCE(o.opened_articles, 0) AS opened_articles,
            COALESCE(f.finished_articles, 0) AS finished_articles,
            COALESCE(du.avg_read_sec, 0.0) AS avg_read_sec,
            COALESCE(v.collect_count, 0) AS collect_count
          FROM (
            SELECT 'A2' AS difficulty, 1 AS ord
            UNION ALL SELECT 'B1', 2
            UNION ALL SELECT 'B2', 3
            UNION ALL SELECT 'C1', 4
          ) d
          LEFT JOIN (
            SELECT difficulty, COUNT(*) AS opened_articles
            FROM opened
            GROUP BY difficulty
          ) o ON o.difficulty = d.difficulty
          LEFT JOIN finish_agg f ON f.difficulty = d.difficulty
          LEFT JOIN duration_agg du ON du.difficulty = d.difficulty
          LEFT JOIN vocab_agg v ON v.difficulty = d.difficulty
          ORDER BY d.ord ASC
          ''').get();

    return rows
        .map((QueryRow row) {
          final opened = row.read<int>('opened_articles');
          final finished = row.read<int>('finished_articles');
          final avgSec = row.read<double>('avg_read_sec');
          final vocabCnt = row.read<int>('collect_count');
          return DifficultyAnalysisStat(
            difficulty: row.read<String>('difficulty'),
            openedArticles: opened,
            finishedArticles: finished,
            avgReadSeconds: avgSec,
            completionRate: opened > 0
                ? (finished / opened).clamp(0.0, 1.0)
                : 0.0,
            totalVocabCount: vocabCnt,
            avgVocabPerArticle: opened > 0 ? vocabCnt / opened : 0.0,
          );
        })
        .toList(growable: false);
  }

  static String _formatDateKey(DateTime date) {
    final y = date.year.toString().padLeft(4, '0');
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }
}
