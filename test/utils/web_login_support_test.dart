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

    test('未传参时读取当前运行平台（测试宿主机非移动端/鸿蒙）', () {
      expect(platformSupportsInAppWebLogin(), isFalse);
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
