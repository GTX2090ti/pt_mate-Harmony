import 'dart:io';

import 'package:flutter/foundation.dart';

/// 测试用平台能力覆盖；仅测试设置，使用后需重置为 null。
@visibleForTesting
bool? debugSupportsInAppWebLoginOverride;

/// 是否支持在 App 内打开网页登录页并自动提取 Cookie。
///
/// Android、iOS 与鸿蒙走同一条 WebView 登录流程，其它桌面平台只提供
/// 手动输入 Cookie。
bool supportsInAppWebLogin() {
  return debugSupportsInAppWebLoginOverride ?? platformSupportsInAppWebLogin();
}

/// 纯逻辑平台判断，便于单元测试直接覆盖各平台组合。
@visibleForTesting
bool platformSupportsInAppWebLogin({
  bool? isAndroid,
  bool? isIOS,
  bool? isOhos,
}) {
  // 不使用 `Platform.isOhos`：Dart SDK 源码里虽有该 getter，但当前
  // flutter_patched_sdk（platform_strong.dill）未编入它，运行时调用会抛
  // NoSuchMethodError；`operatingSystem == 'ohos'` 与 SDK 中 isOhos 的实现一致。
  return (isAndroid ?? Platform.isAndroid) ||
      (isIOS ?? Platform.isIOS) ||
      (isOhos ?? Platform.operatingSystem == 'ohos');
}
