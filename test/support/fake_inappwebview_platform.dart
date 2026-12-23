import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// 测试用 flutter_inappwebview 平台替身。
///
/// `CookieManager.instance` 是进程级静态单例，首次创建时会绑定当时的
/// PlatformCookieManager；因此同一测试文件内多次安装平台时必须复用同一个
/// [FakeCookieManager]，只重置其状态。
final FakeCookieManager sharedFakeCookieManager = FakeCookieManager();

class FakeInAppWebViewPlatform extends InAppWebViewPlatform {
  FakeInAppWebViewPlatform._(this.cookieManager);

  final FakeCookieManager cookieManager;
  FakeInAppWebViewWidget? lastWidget;
  FakeWebViewController? lastController;

  bool get webViewCreated => lastWidget != null;

  /// 安装/切换为测试替身平台并清空上一次的 Cookie 与 WebView 记录。
  static FakeInAppWebViewPlatform install() {
    sharedFakeCookieManager.reset();
    final platform = FakeInAppWebViewPlatform._(sharedFakeCookieManager);
    InAppWebViewPlatform.instance = platform;
    return platform;
  }

  @override
  PlatformCookieManager createPlatformCookieManager(
    PlatformCookieManagerCreationParams params,
  ) => cookieManager;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) {
    final controller = FakeWebViewController();
    lastController = controller;
    final widget = FakeInAppWebViewWidget(params, controller);
    lastWidget = widget;
    return widget;
  }
}

class FakeCookieManager extends PlatformCookieManager {
  FakeCookieManager()
    : super.implementation(const PlatformCookieManagerCreationParams());

  List<Cookie> cookies = [];
  final List<String> deletedNames = [];
  final List<String?> deletedDomains = [];
  final List<String> deletedPaths = [];
  final List<Map<String, String?>> setCookieCalls = [];
  int deleteAllCalls = 0;
  Completer<void>? deleteAllGate;

  void reset() {
    cookies = [];
    deletedNames.clear();
    deletedDomains.clear();
    deletedPaths.clear();
    setCookieCalls.clear();
    deleteAllCalls = 0;
    deleteAllGate = null;
  }

  @override
  Future<bool> setCookie({
    required WebUri url,
    required String name,
    required String value,
    String path = "/",
    String? domain,
    int? expiresDate,
    int? maxAge,
    bool? isSecure,
    bool? isHttpOnly,
    HTTPCookieSameSitePolicy? sameSite,
    PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async {
    setCookieCalls.add({
      'name': name,
      'value': value,
      'domain': domain,
      'path': path,
      'isHttpOnly': isHttpOnly?.toString(),
    });
    return true;
  }

  @override
  Future<List<Cookie>> getCookies({
    required WebUri url,
    PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async => List<Cookie>.of(cookies);

  @override
  Future<bool> deleteCookie({
    required WebUri url,
    required String name,
    String path = "/",
    String? domain,
    PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async {
    deletedNames.add(name);
    deletedDomains.add(domain);
    deletedPaths.add(path);
    return true;
  }

  @override
  Future<bool> deleteCookies({
    required WebUri url,
    String path = "/",
    String? domain,
    PlatformInAppWebViewController? iosBelow11WebViewController,
    PlatformInAppWebViewController? webViewController,
  }) async => true;

  @override
  Future<bool> deleteAllCookies() async {
    deleteAllCalls++;
    final gate = deleteAllGate;
    if (gate != null) await gate.future;
    return true;
  }

  @override
  Future<bool> removeSessionCookies() async => true;

  @override
  Future<List<Cookie>> getAllCookies() async => List<Cookie>.of(cookies);
}

class FakeInAppWebViewWidget extends PlatformInAppWebViewWidget {
  FakeInAppWebViewWidget(super.params, this.controller)
    : super.implementation();

  final FakeWebViewController controller;
  bool created = false;

  @override
  Widget build(BuildContext context) {
    if (!created) {
      created = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        params.onWebViewCreated?.call(controllerFromPlatform(controller));
      });
    }
    return const SizedBox.expand();
  }

  @override
  T controllerFromPlatform<T>(PlatformInAppWebViewController controller) =>
      params.controllerFromPlatform!(controller) as T;

  @override
  void dispose() {}

  void emitLoadStart(WebUri url) {
    params.onLoadStart?.call(controllerFromPlatform(controller), url);
  }

  void emitLoadStop(WebUri url) {
    params.onLoadStop?.call(controllerFromPlatform(controller), url);
  }
}

class FakeWebViewController extends PlatformInAppWebViewController {
  FakeWebViewController()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );

  String html = '';
  int reloadCalls = 0;

  @override
  Future<String?> getHtml() async => html;

  @override
  Future<void> reload() async {
    reloadCalls++;
  }
}
