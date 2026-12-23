import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/web_adapter.dart';

import '../support/fake_inappwebview_platform.dart';

const _cookieConfig = SiteConfig(
  id: 'cookie-sync',
  name: 'Cookie Sync',
  baseUrl: 'https://example.com',
  cookie: 'uid=1; pass=a=b; bad; =empty',
);

void main() {
  late FakeInAppWebViewPlatform platform;

  setUp(() {
    platform = FakeInAppWebViewPlatform.install();
    debugDefaultTargetPlatformOverride = null;
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  test('Android 显式同步 Cookie 到 WebView', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await WebAdapterCore.syncCookiesToWebView(_cookieConfig);

    expect(sharedFakeCookieManager.setCookieCalls, [
      {
        'name': 'uid',
        'value': '1',
        'domain': 'example.com',
        'path': '/',
        'isHttpOnly': 'true',
      },
      {
        'name': 'pass',
        'value': 'a=b',
        'domain': 'example.com',
        'path': '/',
        'isHttpOnly': 'true',
      },
    ]);
    expect(platform.webViewCreated, isFalse);
  });

  test('鸿蒙（TargetPlatform.ohos）同样同步 Cookie 到 WebView', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    await WebAdapterCore.syncCookiesToWebView(_cookieConfig);

    expect(sharedFakeCookieManager.setCookieCalls.map((c) => c['name']), [
      'uid',
      'pass',
    ]);
    expect(sharedFakeCookieManager.setCookieCalls.first['value'], '1');
    expect(sharedFakeCookieManager.setCookieCalls.last['value'], 'a=b');
    expect(
      sharedFakeCookieManager.setCookieCalls.first['domain'],
      'example.com',
    );
  });

  test('iOS 与桌面平台保持 no-op', () async {
    for (final target in [
      TargetPlatform.iOS,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = target;
      await WebAdapterCore.syncCookiesToWebView(_cookieConfig);
    }
    expect(sharedFakeCookieManager.setCookieCalls, isEmpty);
  });

  test('无 Cookie 或非 HTTP(S) 站点不写入 WebView', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.ohos;
    await WebAdapterCore.syncCookiesToWebView(
      const SiteConfig(
        id: 'empty',
        name: 'Empty',
        baseUrl: 'https://example.com',
      ),
    );
    await WebAdapterCore.syncCookiesToWebView(
      const SiteConfig(
        id: 'bad',
        name: 'Bad',
        baseUrl: 'not a url',
        cookie: 'uid=1',
      ),
    );
    expect(sharedFakeCookieManager.setCookieCalls, isEmpty);
  });
}
