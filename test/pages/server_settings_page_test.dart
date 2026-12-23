import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/server_settings_page.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/utils/web_login_support.dart';
import 'package:pt_mate/widgets/web_login_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_inappwebview_platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final storage = StorageService.instance;
  late Map<String, String> secureValues;

  setUp(() async {
    final sites = List.generate(
      12,
      (index) => SiteConfig(
        id: 'site-${index + 1}',
        name: '站点 ${index + 1}',
        baseUrl: 'https://site-${index + 1}.example',
        siteColor: Colors.blue.toARGB32(),
      ),
    );
    SharedPreferences.setMockInitialValues({
      StorageKeys.siteConfigs: jsonEncode(
        sites.map((site) => site.toJson()).toList(),
      ),
      StorageKeys.activeSiteId: sites.first.id,
      StorageKeys.healthStatuses: jsonEncode({
        sites.first.id: HealthStatus(
          ok: true,
          updatedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        ).toJson(),
      }),
      StorageKeys.lastSiteHealthRefreshCheck:
          DateTime.now().millisecondsSinceEpoch,
    });
    storage.resetForTest();
    storage.overridePlatformForTest(TargetPlatform.iOS);
    secureValues = <String, String>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          final arguments = call.arguments as Map<dynamic, dynamic>?;
          final key = arguments?['key'] as String?;
          switch (call.method) {
            case 'write':
              secureValues[key!] = arguments!['value'] as String;
              return null;
            case 'read':
              return secureValues[key];
            case 'delete':
              secureValues.remove(key);
              return null;
            case 'readAll':
              return Map<String, String>.from(secureValues);
            default:
              return null;
          }
        });
    await storage.initializeSecureStorage();
    expect(await storage.loadSiteConfigs(), hasLength(12));
  });

  tearDown(() async {
    debugSupportsInAppWebLoginOverride = null;
    await storage.waitForPendingSecureStorageCleanup();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    storage.resetForTest();
  });

  Future<void> pumpPage(WidgetTester tester) {
    return tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider(
          create: (_) => DisplaySettingsManager(storage),
          child: const ServerSettingsPage(),
        ),
      ),
    );
  }

  testWidgets('手机顶部操作固定，最后访问与刷新时间分开显示', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpPage(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('站点 1').evaluate().isNotEmpty) {
        break;
      }
    }
    expect(find.text('站点 1'), findsOneWidget);

    expect(find.text('当前'), findsOneWidget);
    expect(find.text('最后访问 —'), findsWidgets);
    expect(find.text('2 分钟前刷新'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -5000));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('站点 12'), findsOneWidget);

    final lastCard = find.ancestor(
      of: find.text('站点 12'),
      matching: find.byType(Card),
    );
    final addSite = find.byKey(const ValueKey('add-site-button'));

    expect(lastCard, findsOneWidget);
    expect(addSite, findsOneWidget);
    expect(
      tester.getTopLeft(lastCard).dy,
      greaterThan(tester.getBottomLeft(addSite).dy),
    );
  });

  testWidgets('桌面配置使用对齐的表头与顶部操作栏', (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await pumpPage(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    for (var attempt = 0; attempt < 50; attempt++) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.text('站点 1').evaluate().isNotEmpty) break;
    }

    final firstSite = find.text('站点 1');
    final heading = find.text('站点信息');
    final addSite = find.byKey(const ValueKey('add-site-button'));
    expect(firstSite, findsOneWidget);
    expect(heading, findsOneWidget);
    expect(find.text('最后访问'), findsOneWidget);
    expect(find.text('更新'), findsOneWidget);
    expect(find.text('2 分钟前'), findsOneWidget);
    expect(
      tester.getTopLeft(heading).dx,
      closeTo(tester.getTopLeft(firstSite).dx, 1),
    );
    expect(
      tester.getBottomLeft(addSite).dy,
      lessThan(tester.getTopLeft(heading).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面向下排序后保存正确位置', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpPage(tester);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('排序'));
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_handle);
    final start = tester.getCenter(handles.first);
    final end = tester.getCenter(handles.at(2)) - const Offset(0, 12);
    final drag = await tester.startGesture(start);
    await tester.pump();
    await drag.moveTo(Offset.lerp(start, end, 0.4)!);
    await tester.pump(const Duration(milliseconds: 300));
    await drag.moveTo(end);
    await tester.pump(const Duration(milliseconds: 400));
    await drag.up();
    await tester.pumpAndSettle();
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    final saved = await tester.runAsync(() => storage.loadSiteConfigs());
    expect(saved!.take(3).map((site) => site.id), [
      'site-2',
      'site-3',
      'site-1',
    ]);
  });
  testWidgets('添加自定义站点后宽屏分栏，密钥默认隐藏且可切换', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: SiteEditPage()));
    await tester.tap(find.text('自定义'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('基本信息')).dx,
      lessThan(tester.getTopLeft(find.text('功能配置')).dx),
    );
    expect(find.widgetWithText(FilledButton, '添加站点'), findsOneWidget);
    expect(find.byTooltip('测试连接'), findsOneWidget);
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any((field) => field.obscureText),
      isTrue,
    );
    await tester.tap(find.byTooltip('显示密钥'));
    await tester.pump();
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .any((field) => field.obscureText),
      isFalse,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机编辑回填原配置，滚动时保留底部操作', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final site = SiteConfig(
      id: 'custom',
      name: '我的站点',
      baseUrl: 'https://custom.example/',
      apiKey: 'test-key',
      siteColor: 0xff1689ff,
    );
    await tester.pumpWidget(MaterialApp(home: SiteEditPage(site: site)));
    await tester.pumpAndSettle();
    expect(find.text('我的站点'), findsOneWidget);
    expect(find.text('https://custom.example/'), findsOneWidget);
    expect(find.byTooltip('显示密钥'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsWidgets);
    final save = find.text('保存');
    final top = tester.getTopLeft(save);
    expect(
      tester.getTopLeft(find.text('功能配置')).dy,
      greaterThan(tester.getTopLeft(find.text('基本信息')).dy),
    );
    await tester.drag(find.text('基本信息'), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(save), top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Cookie 站点在鸿蒙等移动平台显示网页登录入口并保留手动输入', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    debugSupportsInAppWebLoginOverride = true;
    final site = SiteConfig(
      id: 'cookie-site',
      name: 'Cookie 站点',
      baseUrl: 'https://cookie.example/',
      siteType: SiteType.nexusphpweb,
    );
    await tester.pumpWidget(MaterialApp(home: SiteEditPage(site: site)));
    await tester.pumpAndSettle();

    expect(find.text('打开登录页面'), findsOneWidget);
    expect(find.text('我要手动输入cookie'), findsOneWidget);
    expect(find.text('请手动输入从浏览器获取的Cookie字符串'), findsNothing);

    final manualToggle = find.text('我要手动输入cookie');
    await tester.ensureVisible(manualToggle);
    await tester.pumpAndSettle();
    await tester.tap(manualToggle);
    await tester.pump();
    expect(find.text('请手动输入从浏览器获取的Cookie字符串'), findsOneWidget);
    expect(find.text('收起手动输入'), findsOneWidget);

    // 收起分支：再点一次恢复折叠，不显示手动输入框。
    final collapseToggle = find.text('收起手动输入');
    await tester.ensureVisible(collapseToggle);
    await tester.pumpAndSettle();
    await tester.tap(collapseToggle);
    await tester.pump();
    expect(find.text('请手动输入从浏览器获取的Cookie字符串'), findsNothing);
    expect(find.text('我要手动输入cookie'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('非移动平台 Cookie 站点不显示网页登录入口，只能手动输入', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    debugSupportsInAppWebLoginOverride = false;
    // 明确验证 override=false 生效，而不是依赖测试宿主机恰好是非移动平台。
    expect(supportsInAppWebLogin(), isFalse);
    final site = SiteConfig(
      id: 'cookie-site',
      name: 'Cookie 站点',
      baseUrl: 'https://cookie.example/',
      siteType: SiteType.nexusphpweb,
    );
    await tester.pumpWidget(MaterialApp(home: SiteEditPage(site: site)));
    await tester.pumpAndSettle();

    expect(find.text('打开登录页面'), findsNothing);
    expect(find.text('我要手动输入cookie'), findsNothing);
    expect(find.text('请手动输入从浏览器获取的Cookie字符串'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('编辑 Cookie 站点且 openLogin=true 时自动打开网页登录页', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    debugSupportsInAppWebLoginOverride = true;
    final previousPlatform = InAppWebViewPlatform.instance;
    FakeInAppWebViewPlatform.install();
    addTearDown(() {
      if (previousPlatform != null) {
        InAppWebViewPlatform.instance = previousPlatform;
      }
    });

    final site = SiteConfig(
      id: 'cookie-site',
      name: 'Cookie 站点',
      baseUrl: 'https://cookie.example/',
      siteType: SiteType.nexusphpweb,
    );
    await tester.pumpWidget(
      MaterialApp(home: SiteEditPage(site: site, openLogin: true)),
    );
    for (
      var i = 0;
      i < 50 && find.byType(WebLoginWidget).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.byType(WebLoginWidget), findsOneWidget);
    expect(find.text('网站登录'), findsOneWidget);
    await tester.pump();
    await tester.pump();
    expect(find.byType(InAppWebView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('未获取 Cookie 时点获取提示「去登录」并可打开网页登录页', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    debugSupportsInAppWebLoginOverride = true;
    final previousPlatform = InAppWebViewPlatform.instance;
    FakeInAppWebViewPlatform.install();
    addTearDown(() {
      if (previousPlatform != null) {
        InAppWebViewPlatform.instance = previousPlatform;
      }
    });

    final site = SiteConfig(
      id: 'cookie-site',
      name: 'Cookie 站点',
      baseUrl: 'https://cookie.example/',
      siteType: SiteType.nexusphpweb,
    );
    await tester.pumpWidget(MaterialApp(home: SiteEditPage(site: site)));
    await tester.pumpAndSettle();

    final fetch = find.text('获取');
    await tester.ensureVisible(fetch);
    await tester.pumpAndSettle();
    await tester.tap(fetch);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('请先完成登录获取Cookie'), findsOneWidget);
    expect(find.text('去登录'), findsOneWidget);
    await tester.tap(find.text('去登录'));
    for (
      var i = 0;
      i < 20 && find.byType(WebLoginWidget).evaluate().isEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.byType(WebLoginWidget), findsOneWidget);

    // 让通知条自动收起的计时器走完，避免测试结束残留 pending timer。
    await tester.pump(const Duration(seconds: 4));
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
