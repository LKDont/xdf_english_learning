import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 全局网络连通状态（系统真实网络状态为主，调试页手动模拟开关兜底）。
@immutable
class NetworkStatusState {
  const NetworkStatusState({
    this.systemOffline = false,
    this.simulatedOffline = false,
  });

  /// 来自系统底层网络监听（手机飞行模式、Wi-Fi/蜂窝断开、浏览器断网等）。
  final bool systemOffline;

  /// 来自「埋点调试与数据分析」页的手动模拟断网开关。
  final bool simulatedOffline;

  /// 全局综合离线判定：系统断网或开启调试模拟断网任一成立即为离线。
  bool get isOffline => systemOffline || simulatedOffline;

  NetworkStatusState copyWith({bool? systemOffline, bool? simulatedOffline}) {
    return NetworkStatusState(
      systemOffline: systemOffline ?? this.systemOffline,
      simulatedOffline: simulatedOffline ?? this.simulatedOffline,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    return other is NetworkStatusState &&
        other.systemOffline == systemOffline &&
        other.simulatedOffline == simulatedOffline;
  }

  @override
  int get hashCode => Object.hash(systemOffline, simulatedOffline);

  @override
  String toString() =>
      'NetworkStatusState(systemOffline: $systemOffline, simulatedOffline: $simulatedOffline)';
}

/// 可注入的系统网络状态监测抽象（便于在单元测试中模拟系统飞行模式切换）。
abstract class SystemConnectivityMonitor {
  Future<List<ConnectivityResult>> checkConnectivity();

  Stream<List<ConnectivityResult>> get onConnectivityChanged;

  /// 根据 `connectivity_plus` 返回的连接列表判定系统是否断网：
  /// 结果为空或不含任一有效上网通道（`wifi`/`mobile`/`ethernet`/`vpn`/`other`）时判定为离线。
  static bool isSystemOfflineFromResults(List<ConnectivityResult> results) {
    if (results.isEmpty) {
      return true;
    }
    const onlineTypes = <ConnectivityResult>{
      ConnectivityResult.wifi,
      ConnectivityResult.mobile,
      ConnectivityResult.ethernet,
      ConnectivityResult.vpn,
      ConnectivityResult.other,
    };
    return !results.any(onlineTypes.contains);
  }
}

/// 基于 `connectivity_plus` 的三端（Android / iOS / Web）系统网络监测默认实现。
class ConnectivityPlusMonitor implements SystemConnectivityMonitor {
  ConnectivityPlusMonitor({Connectivity? connectivity})
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() {
    return _connectivity.checkConnectivity();
  }

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      _connectivity.onConnectivityChanged;
}

final Provider<SystemConnectivityMonitor> systemConnectivityMonitorProvider =
    Provider<SystemConnectivityMonitor>((Ref ref) => ConnectivityPlusMonitor());

/// 全局网络状态控制器：订阅系统真实网络变化，并管理调试面板模拟开关。
class NetworkStatusController extends Notifier<NetworkStatusState> {
  StreamSubscription<List<ConnectivityResult>>? _subscription;
  bool _disposed = false;
  bool _systemOverrideActive = false;

  @override
  NetworkStatusState build() {
    _disposed = false;
    _systemOverrideActive = false;
    final monitor = ref.watch(systemConnectivityMonitorProvider);

    ref.onDispose(() {
      _disposed = true;
      unawaited(_subscription?.cancel());
      _subscription = null;
    });

    unawaited(_startMonitoring(monitor));
    return const NetworkStatusState();
  }

  Future<void> _startMonitoring(SystemConnectivityMonitor monitor) async {
    try {
      final initialResults = await monitor.checkConnectivity();
      if (!_disposed && !_systemOverrideActive) {
        _applySystemResults(initialResults);
      }
    } on MissingPluginException {
      // 无原生通道（例如纯单测环境）时优雅回退为系统在线，不抛出异常
      return;
    } on PlatformException {
      return;
    } on Object {
      return;
    }

    if (_disposed) {
      return;
    }

    try {
      _subscription = monitor.onConnectivityChanged.listen(
        (List<ConnectivityResult> results) {
          if (_disposed || _systemOverrideActive) {
            return;
          }
          _applySystemResults(results);
        },
        onError: (Object _) {
          // 忽略平台通道偶发流错误，保持当前状态稳定
        },
      );
    } on MissingPluginException {
      // 无原生事件通道时优雅忽略
    } on PlatformException {
      // 无原生事件通道时优雅忽略
    } on Object {
      // 忽略异常
    }
  }

  void _applySystemResults(List<ConnectivityResult> results) {
    final offline = SystemConnectivityMonitor.isSystemOfflineFromResults(
      results,
    );
    if (state.systemOffline != offline) {
      state = state.copyWith(systemOffline: offline);
    }
  }

  /// 切换调试面板「模拟断网」开关。
  void setSimulatedOffline(bool offline) {
    if (state.simulatedOffline != offline) {
      state = state.copyWith(simulatedOffline: offline);
    }
  }

  void toggleSimulatedOffline() {
    setSimulatedOffline(!state.simulatedOffline);
  }

  /// 仅供测试注入系统断网状态（模拟手机开启/关闭系统飞行模式）。
  void setSystemOfflineForTest(bool offline) {
    _systemOverrideActive = true;
    if (state.systemOffline != offline) {
      state = state.copyWith(systemOffline: offline);
    }
  }
}

/// 完整网络状态 Provider（区分系统真实断网与调试模拟断网）。
final NotifierProvider<NetworkStatusController, NetworkStatusState>
networkStatusProvider =
    NotifierProvider<NetworkStatusController, NetworkStatusState>(
      NetworkStatusController.new,
    );

/// 兼容既有调用方的综合离线布尔控制器（`isOffline = systemOffline || simulatedOffline`）。
class ConnectivityController extends Notifier<bool> {
  @override
  bool build() {
    return ref.watch(
      networkStatusProvider.select((NetworkStatusState s) => s.isOffline),
    );
  }

  bool get isOffline => state;

  void setSimulatedOffline(bool offline) {
    ref.read(networkStatusProvider.notifier).setSimulatedOffline(offline);
  }

  void toggleOffline() {
    ref.read(networkStatusProvider.notifier).toggleSimulatedOffline();
  }
}

/// 全局综合离线布尔 Provider（供远端层、同步引擎、埋点服务与自动补报监听共用）。
final NotifierProvider<ConnectivityController, bool> connectivityProvider =
    NotifierProvider<ConnectivityController, bool>(ConnectivityController.new);
