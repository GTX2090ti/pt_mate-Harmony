import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/web_login_cookie_utils.dart';
import 'package:pt_mate/widgets/web_login_widget.dart';

import '../support/fake_inappwebview_platform.dart';

Cookie _ohosCookie(String name, String value) =>
    Cookie(name: name, value: value);

Future<void> _pumpUntilWebView(
  WidgetTester tester,
  FakeInAppWebViewPlatform platform,
) async {
  for (var i = 0; i < 20 && !platform.webViewCreated; i++) {
    await tester.pump(const Duration(milliseconds: 10));
  }
  expect(platform.webViewCreated, isTrue);
  await tester.pump();
}

void main() {
  late FakeInAppWebViewPlatform platform;

  setUp(() {
    platform = FakeInAppWebViewPlatform.install();
  });

  group(
    'WebLoginCookieUtils（鸿蒙形态 domain/path/expiresDate/sameSite 全 null）',
    () {
      test('同名 Cookie 缺少 domain/path 时跳过清洗，避免误删会话 Cookie', () {
        final cookies = [
          _ohosCookie('cf_clearance', 'old'),
          _ohosCookie('cf_clearance', 'new'),
          _ohosCookie('uid', '42'),
        ];
        expect(cookiesToDeleteForDuplicateNames(cookies), isEmpty);
      });

      test('同名 Cookie 元数据完整时返回除最后一项外的旧项', () {
        final first = Cookie(
          name: 'uid',
          value: 'old',
          domain: '.example.com',
          path: '/',
        );
        final second = Cookie(
          name: 'uid',
          value: 'new',
          domain: '.example.com',
          path: '/',
        );
        final other = Cookie(
          name: 'pass',
          value: 'p',
          domain: '.example.com',
          path: '/',
        );

        expect(cookiesToDeleteForDuplicateNames([first, second, other]), [
          same(first),
        ]);
        // 同一组里混入缺少元数据的项时整组跳过，避免误删。
        expect(
          cookiesToDeleteForDuplicateNames([
            first,
            Cookie(name: 'uid', value: 'broken'),
            second,
          ]),
          isEmpty,
        );
      });

      test('同名 Cookie 固定后者覆盖前者，并统一/补全 c_lang_folder', () {
        final cookies = [
          _ohosCookie('uid', 'old'),
          _ohosCookie('uid', 'new'),
          _ohosCookie('pass', 'secret'),
          _ohosCookie('c_lang_folder', 'eng'),
        ];

        final prepared = prepareLoginCookiesForExport(
          cookies,
          host: 'example.com',
        );
        expect(prepared.any((c) => c.name == 'c_lang_folder'), isTrue);
        expect(
          prepared.firstWhere((c) => c.name == 'c_lang_folder').value,
          'chs',
        );
        expect(
          buildLoginCookieHeader(prepared),
          'uid=new; pass=secret; c_lang_folder=chs',
        );
      });

      test('缺少 c_lang_folder 时自动补充，且元数据保持为空', () {
        final prepared = prepareLoginCookiesForExport([
          _ohosCookie('uid', '1'),
        ], host: 'example.com');
        final lang = prepared.firstWhere((c) => c.name == 'c_lang_folder');
        expect(lang.value, 'chs');
        expect(lang.domain, 'example.com');
        expect(lang.path, '/');
        expect(buildLoginCookieHeader(prepared), 'uid=1; c_lang_folder=chs');
      });
    },
  );

  testWidgets('先 await deleteAllCookies 完成再挂载 WebView', (tester) async {
    final gate = Completer<void>();
    sharedFakeCookieManager.deleteAllGate = gate;

    await tester.pumpWidget(
      MaterialApp(
        home: WebLoginWidget(
          baseUrl: 'https://example.com',
          onCookieReceived: (_) {},
        ),
      ),
    );
    await tester.pump();

    expect(sharedFakeCookieManager.deleteAllCalls, 1);
    expect(platform.webViewCreated, isFalse);
    expect(find.byType(InAppWebView), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pump();
    await _pumpUntilWebView(tester, platform);

    expect(find.byType(InAppWebView), findsOneWidget);
    expect(
      platform.lastWidget!.params.initialUrlRequest!.url.toString(),
      'https://example.com/login.php',
    );
  });

  testWidgets('鸿蒙形态同名 Cookie 在 onLoadStart 清洗时不会调用 deleteCookie', (
    tester,
  ) async {
    sharedFakeCookieManager.cookies = [
      _ohosCookie('cf_clearance', 'old'),
      _ohosCookie('cf_clearance', 'new'),
      _ohosCookie('uid', '42'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: WebLoginWidget(
          baseUrl: 'https://example.com',
          onCookieReceived: (_) {},
        ),
      ),
    );
    await _pumpUntilWebView(tester, platform);

    platform.lastWidget!.emitLoadStart(WebUri('https://example.com/'));
    await tester.pump();
    await tester.pump();

    expect(sharedFakeCookieManager.deletedNames, isEmpty);
  });

  testWidgets('元数据完整时 onLoadStart 仅删除同名旧项', (tester) async {
    sharedFakeCookieManager.cookies = [
      Cookie(name: 'uid', value: 'old', domain: '.example.com', path: '/'),
      Cookie(name: 'uid', value: 'new', domain: '.example.com', path: '/'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: WebLoginWidget(
          baseUrl: 'https://example.com',
          onCookieReceived: (_) {},
        ),
      ),
    );
    await _pumpUntilWebView(tester, platform);

    platform.lastWidget!.emitLoadStart(WebUri('https://example.com/'));
    await tester.pump();
    await tester.pump();

    expect(sharedFakeCookieManager.deletedNames, ['uid']);
    expect(sharedFakeCookieManager.deletedDomains, ['.example.com']);
    expect(sharedFakeCookieManager.deletedPaths, ['/']);
  });

  testWidgets('_extractCookie 对同名 Cookie 采用最后一项并补 c_lang_folder', (
    tester,
  ) async {
    sharedFakeCookieManager.cookies = [
      _ohosCookie('uid', 'old'),
      _ohosCookie('uid', 'new'),
      _ohosCookie('pass', 'secret'),
    ];
    String? received;

    await tester.pumpWidget(
      MaterialApp(
        home: WebLoginWidget(
          baseUrl: 'https://example.com',
          onCookieReceived: (cookie) => received = cookie,
        ),
      ),
    );
    await _pumpUntilWebView(tester, platform);
    platform.lastController!.html = '''
      <html><head><title>控制面板</title></head>
      <body><a href="userdetails.php">控制面板</a><a href="logout.php">退出</a></body>
      </html>
    ''';

    platform.lastWidget!.emitLoadStop(WebUri('https://example.com/index.php'));
    // _extractCookie 内部等待 1 秒后再读取 CookieManager。
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pump();
    await tester.pump();

    expect(received, 'uid=new; pass=secret; c_lang_folder=chs');
    expect(find.text('Cookie 获取成功！如有二次验证请继续操作，完成后请手动关闭此页面'), findsOneWidget);

    // 清理通知自动关闭计时器，避免测试结束仍有 pending timer。
    await tester.pump(const Duration(seconds: 6));
    await tester.pump();
  });
}
