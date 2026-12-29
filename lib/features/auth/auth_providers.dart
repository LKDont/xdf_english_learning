import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/analytics/analytics_models.dart';
import '../../core/analytics/analytics_providers.dart';
import '../../core/db/database_providers.dart';
import '../../core/mock/connectivity_service.dart';
import '../../core/mock/mock_remote_client.dart';
import '../../core/mock/mock_token_service.dart';
import 'auth_repository.dart';

/// 全局鉴权状态枚举。
enum AuthStatus { initializing, unauthenticated, authenticated }

/// 全局鉴权状态模型。
class AuthState {
  const AuthState({
    required this.status,
    this.session,
    this.isSubmitting = false,
    this.errorMessage,
  });

  const AuthState.initializing() : this(status: AuthStatus.initializing);

  const AuthState.unauthenticated({
    bool isSubmitting = false,
    String? errorMessage,
  }) : this(
         status: AuthStatus.unauthenticated,
         isSubmitting: isSubmitting,
         errorMessage: errorMessage,
       );

  const AuthState.authenticated(AuthSession session)
    : this(status: AuthStatus.authenticated, session: session);

  final AuthStatus status;
  final AuthSession? session;
  final bool isSubmitting;
  final String? errorMessage;

  AuthState copyWith({
    AuthStatus? status,
    AuthSession? session,
    bool clearSession = false,
    bool? isSubmitting,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AuthState(
      status: status ?? this.status,
      session: clearSession ? null : (session ?? this.session),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final Provider<AuthRepository> authRepositoryProvider =
    Provider<AuthRepository>((Ref ref) {
      return AuthRepository(
        db: ref.watch(appDatabaseProvider),
        tokenService: ref.watch(mockTokenServiceProvider),
      );
    });

/// 全局鉴权控制器：负责冷启动恢复、登录、注册、退出及 401 强制登出。
class AuthController extends Notifier<AuthState> {
  bool _disposed = false;

  @override
  AuthState build() {
    _disposed = false;
    ref.onDispose(() {
      _disposed = true;
    });
    unawaited(Future<void>.microtask(bootstrap));
    return const AuthState.initializing();
  }

  Future<void> bootstrap() async {
    try {
      final session = await ref.read(authRepositoryProvider).restoreSession();
      if (_disposed) {
        return;
      }
      if (session != null) {
        state = AuthState.authenticated(session);
        if (ref.read(connectivityProvider)) {
          unawaited(
            ref.read(analyticsServiceProvider).track(
              AnalyticsEventNames.offlineHit,
              const <String, Object?>{'scene': 'auth'},
            ),
          );
        }
        if (ref.read(connectivityProvider)) {
          unawaited(
            ref.read(analyticsServiceProvider).track(
              AnalyticsEventNames.offlineHit,
              const <String, Object?>{'scene': 'auth'},
            ),
          );
        }
      } else {
        state = const AuthState.unauthenticated();
      }
    } on Object catch (error, stackTrace) {
      debugPrint('AuthController.bootstrap failed: $error\n$stackTrace');
      if (_disposed) {
        return;
      }
      state = const AuthState.unauthenticated();
    }
  }

  Future<bool> login({required String email, required String password}) async {
    if (state.isSubmitting) {
      return false;
    }
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final session = await ref
          .read(authRepositoryProvider)
          .login(email: email, password: password);
      if (_disposed) {
        return false;
      }
      state = AuthState.authenticated(session);
      return true;
    } on AuthException catch (e) {
      if (!_disposed) {
        state = AuthState.unauthenticated(errorMessage: e.message);
      }
      return false;
    } on Object catch (error, stackTrace) {
      debugPrint('AuthController.login failed: $error\n$stackTrace');
      if (!_disposed) {
        state = const AuthState.unauthenticated(errorMessage: '登录失败，请稍后重试');
      }
      return false;
    }
  }

  Future<bool> register({
    required String nickname,
    required String email,
    required String password,
    required String confirmPassword,
  }) async {
    if (state.isSubmitting) {
      return false;
    }
    state = state.copyWith(isSubmitting: true, clearError: true);
    try {
      final session = await ref
          .read(authRepositoryProvider)
          .register(
            nickname: nickname,
            email: email,
            password: password,
            confirmPassword: confirmPassword,
          );
      if (_disposed) {
        return false;
      }
      state = AuthState.authenticated(session);
      return true;
    } on AuthException catch (e) {
      if (!_disposed) {
        state = AuthState.unauthenticated(errorMessage: e.message);
      }
      return false;
    } on Object catch (error, stackTrace) {
      debugPrint('AuthController.register failed: $error\n$stackTrace');
      if (!_disposed) {
        state = const AuthState.unauthenticated(errorMessage: '注册失败，请稍后重试');
      }
      return false;
    }
  }

  Future<void> logout({String? notice}) async {
    await ref.read(authRepositoryProvider).logout();
    if (_disposed) {
      return;
    }
    state = AuthState.unauthenticated(errorMessage: notice);
  }

  /// 响应远端 401 鉴权失败，清理本地失效凭证并退回登录页。
  Future<void> handleUnauthorized([String message = '登录状态已失效，请重新登录']) async {
    await logout(notice: message);
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }
}

final NotifierProvider<AuthController, AuthState> authControllerProvider =
    NotifierProvider<AuthController, AuthState>(AuthController.new);

/// 全局远端数据源 Provider（统一接入 Token 验签、断网拦截与 401 自动登出）。
final Provider<RemoteDataSource> remoteDataSourceProvider =
    Provider<RemoteDataSource>((Ref ref) {
      final tokenService = ref.watch(mockTokenServiceProvider);
      return MockRemoteDataSource(
        tokenService: tokenService,
        isOffline: () => ref.read(connectivityProvider),
        onUnauthorized: () {
          unawaited(
            ref.read(authControllerProvider.notifier).handleUnauthorized(),
          );
        },
      );
    });
