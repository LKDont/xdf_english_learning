import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 全局网络连通与「模拟断网 / 飞行模式」状态控制器。
///
/// 状态值为 `isOffline`（默认 `false` 表示在线）。
class ConnectivityController extends Notifier<bool> {
  @override
  bool build() => false;

  bool get isOffline => state;

  void setSimulatedOffline(bool offline) {
    state = offline;
  }

  void toggleOffline() {
    state = !state;
  }
}

/// 全局离线状态 Provider（供 Mock 远端层、同步引擎与埋点服务共用）。
final NotifierProvider<ConnectivityController, bool> connectivityProvider =
    NotifierProvider<ConnectivityController, bool>(ConnectivityController.new);
