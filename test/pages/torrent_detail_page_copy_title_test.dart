import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/torrent_detail_page.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/utils/notification_helper.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final storage = StorageService.instance;
  late List<MethodCall> platformCalls;
  var clipboardShouldFail = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({StorageKeys.autoLoadImages: false});
    storage.resetForTest();
    ApiService.instance.clearAdapters();
    NotificationHelper.resetForTest();
    platformCalls = <MethodCall>[];
    clipboardShouldFail = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          platformCalls.add(call);
          if (call.method == 'Clipboard.setData' && clipboardShouldFail) {
            throw PlatformException(code: 'unavailable');
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    NotificationHelper.resetForTest();
    ApiService.instance.clearAdapters();
    storage.resetForTest();
  });

  SiteConfig nativeDetailSite() => const SiteConfig(
    id: 'copy-title-test',
    name: '测试站点',
    baseUrl: 'https://example.invalid',
    siteType: SiteType.nexusphpweb,
    features: SiteFeatures(nativeDetail: true),
  );

  Future<void> openDetail(
    WidgetTester tester, {
    required String title,
    Brightness brightness = Brightness.light,
  }) async {
    final siteConfig = nativeDetailSite();
    await tester.runAsync(() => ApiService.instance.getAdapter(siteConfig));
    await tester.pumpWidget(
      Provider<StorageService>.value(
        value: storage,
        child: MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => TorrentDetailPage(
                      torrentItem: TorrentItem(
                        id: '42',
                        name: title,
                        smallDescr: '字幕组',
                        discount: DiscountType.free,
                        tags: const [],
                        discountEndTime: null,
                        downloadUrl: '',
                        description: '<p>种子描述</p>',
                        seeders: 0,
                        leechers: 0,
                        sizeBytes: 0,
                        createdDate: DateTime(2026),
                        imageList: const [],
                        cover: '',
                      ),
                      siteFeatures: const SiteFeatures(),
                      downloaderConfigs: const [],
                      siteConfig: siteConfig,
                    ),
                  ),
                ),
                child: const Text('种子列表'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('种子列表'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump();
  }

  Future<void> closeNotification(WidgetTester tester) async {
    NotificationHelper.resetForTest();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  }

  testWidgets('点击复制标题会复制完整标题并提示成功', (tester) async {
    const title =
        'Blue Planet II S01 2017 2160p UHD BluRay HDR10 HEVC DTS-HD MA 5.1 完整长标题用于验证复制内容不被界面截断';
    await openDetail(tester, title: title);

    final copyTitle = find.byTooltip('复制标题');
    expect(copyTitle, findsOneWidget);
    expect(find.byTooltip('复制链接'), findsOneWidget);

    await tester.tap(copyTitle);
    await tester.pumpAndSettle();

    final clipboardCalls = platformCalls
        .where((call) => call.method == 'Clipboard.setData')
        .toList();
    expect(clipboardCalls, hasLength(1));
    final args = clipboardCalls.single.arguments as Map<Object?, Object?>;
    expect(args['text'], title);
    expect(find.text('已复制标题'), findsOneWidget);
    expect(find.text('复制标题失败'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeNotification(tester);
  });

  testWidgets('剪贴板写入失败时显示可读错误', (tester) async {
    clipboardShouldFail = true;
    await openDetail(tester, title: '测试种子');

    await tester.tap(find.byTooltip('复制标题'));
    await tester.pumpAndSettle();

    expect(find.text('复制标题失败'), findsOneWidget);
    expect(find.text('系统剪贴板暂不可用'), findsOneWidget);
    expect(find.text('已复制标题'), findsNothing);
    expect(tester.takeException(), isNull);
    await closeNotification(tester);
  });

  for (final width in [320.0, 1280.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('复制标题入口 ${width.toInt()}px ${brightness.name} 不溢出', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 760);
        addTearDown(tester.view.reset);
        const title =
            'Blue Planet II S01 2017 2160p UHD BluRay HDR10 HEVC DTS-HD MA 5.1 ';
        await openDetail(tester, title: title * 4, brightness: brightness);
        await tester.pumpAndSettle();

        final copyTitle = find.byTooltip('复制标题');
        expect(copyTitle, findsOneWidget);
        expect(copyTitle.hitTestable(), findsOneWidget);
        expect(find.byTooltip('复制链接'), findsOneWidget);
        expect(find.byTooltip('在浏览器中打开'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(copyTitle);
        await tester.pumpAndSettle();
        expect(find.text('已复制标题'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await closeNotification(tester);
      });
    }
  }
}
