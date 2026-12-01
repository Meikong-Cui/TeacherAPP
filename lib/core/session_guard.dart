import 'package:flutter/foundation.dart';

/// 「登录态已失效」的全局唯一出口。
///
/// ## 为什么需要它
///
/// token 过期后，[ApiClient] 原本只是把 401 包成 `ApiException('...', 401)`
/// 往上抛：用户看到的是某个页面里一行「请求失败（401）」或一个错误码，
/// 然后得自己摸到「我的 → 退出登录」，退出、回登录页、再重新输账号密码。
/// 这条路径既是坏体验，也会让用户误以为"App 坏了"。
///
/// 现在：任意**非登录接口**返回 401 ⇒ 清登录态 + 跳登录页 + 提示「登录已过期」。
/// 配合 `CredentialStore`，登录页上账号（和勾选记住的密码）已经填好，
/// 老师只需点一下「登录」。
class SessionGuard {
  SessionGuard._();

  /// App 启动时注册（见 `main.dart`）。实现方负责清 AuthStore 并跳转。
  static VoidCallback? onExpired;

  /// 登录页读它来决定是否展示「登录已过期，请重新登录」。
  static bool expiredNotice = false;

  static bool _handling = false;

  /// 触发一次「登录已过期」处理。
  ///
  /// **必须防抖**：一个页面同时发 5 个请求，就会拿到 5 个 401；
  /// 不拦的话会连续弹 5 次登录页、5 条提示，甚至和用户正在进行的输入打架。
  /// 这里用 [_handling] + 3 秒冷却窗口把这一波吸掉。
  static void notifyExpired() {
    if (_handling) return;
    _handling = true;
    expiredNotice = true;
    onExpired?.call();
    Future<void>.delayed(const Duration(seconds: 3), () => _handling = false);
  }

  /// 登录页消费掉提示后调用，避免下次进登录页还挂着上次的提示。
  static void consumeNotice() => expiredNotice = false;

  /// 仅测试用：重置内部状态。
  @visibleForTesting
  static void resetForTest() {
    _handling = false;
    expiredNotice = false;
    onExpired = null;
  }
}
