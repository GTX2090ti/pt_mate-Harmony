import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/web_login_support.dart';

void main() {
  setUp(() {
    debugSupportsInAppWebLoginOverride = null;
  });

  tearDown(() {
    debugSupportsInAppWebLoginOverride = null;
  });

  group('platformSupportsInAppWebLogin', () {
    test('Android、iOS、鸿蒙均支持 App 内网页登录', () {
      expect(
        platformSupportsInAppWebLogin(
          isAndroid: true,
          isIOS: false,
          isOhos: false,
        ),
        isTrue,
      );
      expect(
        platformSupportsInAppWebLogin(
          isAndroid: false,
          isIOS: true,
          isOhos: false,
        ),
        isTrue,
      );
      expect(
        platformSupportsInAppWebLogin(
          isAndroid: false,
          isIOS: false,
          isOhos: true,
        ),
        isTrue,
      );
    });

    test('桌面平台不支持，保留手动输入 Cookie', () {
      expect(
        platformSupportsInAppWebLogin(
          isAndroid: false,
          isIOS: false,
          isOhos: false,
        ),
        isFalse,
      );
    });

    test('未传参时与当前运行平台的移动端能力一致', () {
      // 不假设测试宿主机一定是桌面平台：按宿主真实平台推导期望值，
      // 在 Windows/macOS/Linux 与移动端宿主机上都能稳定通过。
      final expected =
          Platform.isAndroid ||
          Platform.isIOS ||
          Platform.operatingSystem == 'ohos';
      expect(platformSupportsInAppWebLogin(), expected);
    });
  });

  group('supportsInAppWebLogin', () {
    test('测试覆盖开关优先于真实平台判断', () {
      debugSupportsInAppWebLoginOverride = true;
      expect(supportsInAppWebLogin(), isTrue);
      debugSupportsInAppWebLoginOverride = false;
      expect(supportsInAppWebLogin(), isFalse);
    });

    test('未设置覆盖时回落到平台判断', () {
      expect(supportsInAppWebLogin(), platformSupportsInAppWebLogin());
    });
  });
}
