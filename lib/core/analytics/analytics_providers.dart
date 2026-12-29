import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/auth_providers.dart';
import '../db/app_database.dart';
import '../db/database_providers.dart';
import '../mock/connectivity_service.dart';
import 'analytics_models.dart';
import 'analytics_queries.dart';
import 'analytics_service.dart';
import 'session_manager.dart';

final Provider<SessionManager> sessionManagerProvider =
    Provider<SessionManager>((Ref ref) => SessionManager());

final Provider<MockAnalyticsEndpoint> mockAnalyticsEndpointProvider =
    Provider<MockAnalyticsEndpoint>((Ref ref) => MockAnalyticsEndpoint());

final Provider<AnalyticsService> analyticsServiceProvider =
    Provider<AnalyticsService>((Ref ref) {
      final service = AnalyticsService(
        db: ref.watch(appDatabaseProvider),
        sessionManager: ref.watch(sessionManagerProvider),
        endpoint: ref.watch(mockAnalyticsEndpointProvider),
        isOffline: () => ref.read(connectivityProvider),
        currentUserId: () =>
            ref.read(authControllerProvider).session?.user.id ?? '',
      );
      ref.onDispose(service.dispose);
      return service;
    });

final Provider<AnalyticsQueries> analyticsQueriesProvider =
    Provider<AnalyticsQueries>((Ref ref) {
      return AnalyticsQueries(db: ref.watch(appDatabaseProvider));
    });

final StreamProvider<AnalyticsQueueStats> analyticsQueueStatsProvider =
    StreamProvider<AnalyticsQueueStats>((Ref ref) {
      return ref.watch(analyticsServiceProvider).watchQueueStats();
    });

final StreamProvider<List<AnalyticsEventRecord>> recentAnalyticsEventsProvider =
    StreamProvider<List<AnalyticsEventRecord>>((Ref ref) {
      return ref.watch(analyticsServiceProvider).watchRecentEvents(limit: 30);
    });
