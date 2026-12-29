import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../db/app_database.dart';
import 'analytics_models.dart';
import 'session_manager.dart';

/// 模拟埋点上报失败异常。
class AnalyticsUploadException implements Exception {
  const AnalyticsUploadException(this.message);

  final String message;

  @override
  String toString() => 'AnalyticsUploadException: $message';
}

/// 模拟服务端批量接收响应。
class MockAnalyticsUploadResponse {
  const MockAnalyticsUploadResponse({
    required this.acceptedCount,
    required this.deduplicatedCount,
  });

  final int acceptedCount;
  final int deduplicatedCount;
}

/// 内置 Mock 埋点接收端：按 `event_id` 幂等去重，支持「模拟上报接口失败」开关。
class MockAnalyticsEndpoint {
  MockAnalyticsEndpoint({this.latency = Duration.zero});

  final Duration latency;
  final Set<String> _receivedEventIds = <String>{};
  bool simulateFailure = false;

  int get receivedUniqueCount => _receivedEventIds.length;

  bool hasReceived(String eventId) => _receivedEventIds.contains(eventId);

  Future<MockAnalyticsUploadResponse> uploadBatch(
    List<AnalyticsEventRecord> batch,
  ) async {
    if (latency > Duration.zero) {
      await Future<void>.delayed(latency);
    }
    if (simulateFailure) {
      throw const AnalyticsUploadException(
        '模拟埋点上报接口失败 (503 Service Unavailable)',
      );
    }
    var accepted = 0;
    var deduplicated = 0;
    for (final event in batch) {
      if (_receivedEventIds.add(event.eventId)) {
        accepted++;
      } else {
        deduplicated++;
      }
    }
    return MockAnalyticsUploadResponse(
      acceptedCount: accepted,
      deduplicatedCount: deduplicated,
    );
  }
}

/// ReadFlow 离线优先埋点 SDK：
/// - 自动注入全部公共参数并校验必填业务参数；
/// - 异步幂等写入本地 SQLite `analytics_events`（绝不阻塞 UI）；
/// - 支持满 10 条 / 15s 定时 / 切后台 / 冷启动 / 切回在线 / 手动触发批量上报（单批最多 20 条）；
/// - 失败按指数退避 `min(300s, 5s * 2^(n-1))` 重试，超 5 次标记 `failed` 并记录最近回执。
class AnalyticsService {
  AnalyticsService({
    required this.db,
    required this.sessionManager,
    required this.endpoint,
    required this.isOffline,
    required this.currentUserId,
    Future<SharedPreferences> Function()? prefsFactory,
    DateTime Function()? clock,
    Uuid? uuid,
    bool enablePeriodicTimer = true,
  }) : _prefsFactory = prefsFactory ?? SharedPreferences.getInstance,
       _clock = clock ?? DateTime.now,
       _uuid = uuid ?? const Uuid() {
    if (enablePeriodicTimer) {
      _periodicTimer = Timer.periodic(periodicFlushInterval, (_) {
        if (!isOffline()) {
          unawaited(flushNow());
        }
      });
    }
  }

  static const String deviceIdPrefKey = 'readflow_analytics_device_id';
  static const int batchSize = 20;
  static const int autoFlushThreshold = 10;
  static const int maxRetryCount = 5;
  static const int maxBackoffSeconds = 300;
  static const Duration periodicFlushInterval = Duration(seconds: 15);

  final AppDatabase db;
  final SessionManager sessionManager;
  final MockAnalyticsEndpoint endpoint;
  final bool Function() isOffline;
  final String Function() currentUserId;
  final Future<SharedPreferences> Function() _prefsFactory;
  final DateTime Function() _clock;
  final Uuid _uuid;

  final ValueNotifier<UploadReceipt?> lastReceiptNotifier =
      ValueNotifier<UploadReceipt?>(null);

  Timer? _periodicTimer;
  String? _deviceId;
  bool _isFlushing = false;
  int _pendingCountSinceFlush = 0;

  UploadReceipt? get lastReceipt => lastReceiptNotifier.value;

  bool get simulateFailure => endpoint.simulateFailure;

  void setSimulateFailure(bool value) {
    endpoint.simulateFailure = value;
  }

  /// 计算指数退避间隔：`min(300s, 5s * 2^(retryCount - 1))`。
  static Duration computeBackoff(int retryCount) {
    if (retryCount <= 0) {
      return Duration.zero;
    }
    final shift = math.min(retryCount - 1, 10);
    final seconds = math.min(maxBackoffSeconds, 5 * (1 << shift));
    return Duration(seconds: seconds);
  }

  /// 获取或生成本地持久化的 `device_id`。
  Future<String> getOrCreateDeviceId() async {
    if (_deviceId != null && _deviceId!.isNotEmpty) {
      return _deviceId!;
    }
    try {
      final prefs = await _prefsFactory();
      final saved = prefs.getString(deviceIdPrefKey);
      if (saved != null && saved.isNotEmpty) {
        _deviceId = saved;
        return saved;
      }
      final generated =
          'dev_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
      await prefs.setString(deviceIdPrefKey, generated);
      _deviceId = generated;
      return generated;
    } on Object {
      _deviceId ??= 'dev_${_uuid.v4().replaceAll('-', '').substring(0, 12)}';
      return _deviceId!;
    }
  }

  /// 异步记录一条埋点事件（按 `event_id` 幂等落库，绝不抛出阻塞 UI）。
  Future<String?> track(
    String eventName,
    Map<String, Object?> payload, {
    String? eventId,
    int? timestampMs,
    bool? offlineOverride,
  }) async {
    try {
      final missing = AnalyticsEventSchema.findMissingKeys(eventName, payload);
      if (missing.isNotEmpty) {
        debugPrint(
          'AnalyticsService: dropped invalid event "$eventName" missing=$missing',
        );
        return null;
      }

      final id = (eventId != null && eventId.trim().isNotEmpty)
          ? eventId.trim()
          : _uuid.v4();
      final deviceId = await getOrCreateDeviceId();
      final nowMs = timestampMs ?? _clock().millisecondsSinceEpoch;
      final offline = offlineOverride ?? isOffline();
      final userId = currentUserId();

      final rowId = await db.insertAnalyticsEventIdempotent(
        AnalyticsEventsCompanion.insert(
          eventId: id,
          eventName: eventName,
          sessionId: sessionManager.currentSessionId,
          userId: userId,
          deviceId: deviceId,
          appVersion: AnalyticsEventSchema.appVersion,
          platform: AnalyticsEventSchema.resolvePlatform(),
          ts: nowMs,
          isOffline: Value<int>(offline ? 1 : 0),
          payloadJson: jsonEncode(payload),
          status: const Value<String>('pending'),
          retryCount: const Value<int>(0),
          nextRetryAt: const Value<int>(0),
          createdAt: nowMs,
        ),
      );

      if (rowId > 0) {
        _pendingCountSinceFlush++;
        if (!offline && _pendingCountSinceFlush >= autoFlushThreshold) {
          unawaited(flushNow());
        }
      }
      return id;
    } on Object catch (error) {
      debugPrint('AnalyticsService.track($eventName) failed: $error');
      return null;
    }
  }

  /// 立即执行一次批量上报（每次最多取 20 条满足退避窗口的 `pending` 事件）。
  ///
  /// 调试面板手动点击「立即批量上报」时可传 `ignoreBackoff: true` 绕过退避等待直接验证。
  Future<UploadReceipt> flushNow({bool ignoreBackoff = false}) async {
    final nowMs = _clock().millisecondsSinceEpoch;
    if (_isFlushing) {
      return lastReceipt ??
          UploadReceipt(timestampMs: nowMs, batchSize: 0, succeeded: true);
    }

    if (isOffline()) {
      final receipt = UploadReceipt(
        timestampMs: nowMs,
        batchSize: 0,
        succeeded: false,
        skippedOffline: true,
        errorMessage: '当前处于离线模式，事件已暂存本地队列',
      );
      lastReceiptNotifier.value = receipt;
      return receipt;
    }

    _isFlushing = true;
    try {
      final query = db.select(db.analyticsEvents)
        ..where((tbl) {
          final isPending = tbl.status.equals('pending');
          if (ignoreBackoff) {
            return isPending;
          }
          return isPending & tbl.nextRetryAt.isSmallerOrEqualValue(nowMs);
        })
        ..orderBy(<OrderingTerm Function(AnalyticsEvents)>[
          (tbl) => OrderingTerm.asc(tbl.ts),
        ])
        ..limit(batchSize);

      final batch = await query.get();
      if (batch.isEmpty) {
        _pendingCountSinceFlush = 0;
        final receipt = UploadReceipt(
          timestampMs: nowMs,
          batchSize: 0,
          succeeded: true,
        );
        lastReceiptNotifier.value = receipt;
        return receipt;
      }

      final eventIds = batch.map((e) => e.eventId).toList(growable: false);
      await (db.update(
        db.analyticsEvents,
      )..where((tbl) => tbl.eventId.isIn(eventIds))).write(
        const AnalyticsEventsCompanion(status: Value<String>('sending')),
      );

      try {
        final response = await endpoint.uploadBatch(batch);
        await (db.update(
          db.analyticsEvents,
        )..where((tbl) => tbl.eventId.isIn(eventIds))).write(
          const AnalyticsEventsCompanion(
            status: Value<String>('sent'),
            lastError: Value<String?>(null),
          ),
        );
        _pendingCountSinceFlush = 0;

        final receipt = UploadReceipt(
          timestampMs: _clock().millisecondsSinceEpoch,
          batchSize: batch.length,
          succeeded: true,
          deduplicatedCount: response.deduplicatedCount,
        );
        lastReceiptNotifier.value = receipt;
        return receipt;
      } on Object catch (error) {
        final errorText = error is AnalyticsUploadException
            ? error.message
            : error.toString();
        final failureNowMs = _clock().millisecondsSinceEpoch;

        await db.transaction(() async {
          for (final item in batch) {
            final nextRetry = item.retryCount + 1;
            if (nextRetry >= maxRetryCount) {
              await (db.update(
                db.analyticsEvents,
              )..where((tbl) => tbl.eventId.equals(item.eventId))).write(
                AnalyticsEventsCompanion(
                  status: const Value<String>('failed'),
                  retryCount: Value<int>(nextRetry),
                  lastError: Value<String?>(errorText),
                ),
              );
            } else {
              final backoff = computeBackoff(nextRetry);
              await (db.update(
                db.analyticsEvents,
              )..where((tbl) => tbl.eventId.equals(item.eventId))).write(
                AnalyticsEventsCompanion(
                  status: const Value<String>('pending'),
                  retryCount: Value<int>(nextRetry),
                  nextRetryAt: Value<int>(
                    failureNowMs + backoff.inMilliseconds,
                  ),
                  lastError: Value<String?>(errorText),
                ),
              );
            }
          }
        });

        final receipt = UploadReceipt(
          timestampMs: failureNowMs,
          batchSize: batch.length,
          succeeded: false,
          errorMessage: errorText,
        );
        lastReceiptNotifier.value = receipt;
        return receipt;
      }
    } finally {
      _isFlushing = false;
    }
  }

  /// 实时监听埋点队列各状态计数。
  Stream<AnalyticsQueueStats> watchQueueStats() {
    return db
        .customSelect(
          '''
          SELECT
            COALESCE(SUM(CASE WHEN status = 'pending' THEN 1 ELSE 0 END), 0) AS pending_cnt,
            COALESCE(SUM(CASE WHEN status = 'sending' THEN 1 ELSE 0 END), 0) AS sending_cnt,
            COALESCE(SUM(CASE WHEN status = 'sent' THEN 1 ELSE 0 END), 0) AS sent_cnt,
            COALESCE(SUM(CASE WHEN status = 'failed' THEN 1 ELSE 0 END), 0) AS failed_cnt
          FROM analytics_events
          ''',
          readsFrom: <ResultSetImplementation<dynamic, dynamic>>{
            db.analyticsEvents,
          },
        )
        .watchSingle()
        .map(
          (QueryRow row) => AnalyticsQueueStats(
            pending: row.read<int>('pending_cnt'),
            sending: row.read<int>('sending_cnt'),
            sent: row.read<int>('sent_cnt'),
            failed: row.read<int>('failed_cnt'),
          ),
        );
  }

  /// 查询最近 N 条事件流明细（默认 30 条，按时间倒序）。
  Future<List<AnalyticsEventRecord>> fetchRecentEvents({int limit = 30}) {
    return (db.select(db.analyticsEvents)
          ..orderBy(<OrderingTerm Function(AnalyticsEvents)>[
            (tbl) => OrderingTerm.desc(tbl.ts),
            (tbl) => OrderingTerm.desc(tbl.createdAt),
          ])
          ..limit(limit))
        .get();
  }

  /// 实时监听最近 N 条事件流明细。
  Stream<List<AnalyticsEventRecord>> watchRecentEvents({int limit = 30}) {
    return (db.select(db.analyticsEvents)
          ..orderBy(<OrderingTerm Function(AnalyticsEvents)>[
            (tbl) => OrderingTerm.desc(tbl.ts),
            (tbl) => OrderingTerm.desc(tbl.createdAt),
          ])
          ..limit(limit))
        .watch();
  }

  void dispose() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    lastReceiptNotifier.dispose();
  }
}
