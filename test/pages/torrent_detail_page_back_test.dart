import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/torrent_detail_page.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/torrent_detail_skeleton.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final storage = StorageService.instance;
  late _TestWebViewPlatform webViewPlatform;
  InAppWebViewPlatform? previousPlatform;

  setUp(() {
    SharedPreferences.setMockInitialValues({StorageKeys.autoLoadImages: false});
    storage.resetForTest();
    ApiService.instance.clearAdapters();
    previousPlatform = InAppWebViewPlatform.instance ?? _TestWebViewPlatform();
    webViewPlatform = _TestWebViewPlatform();
    InAppWebViewPlatform.instance = webViewPlatform;
  });

  tearDown(() {
    ApiService.instance.clearAdapters();
    storage.resetForTest();
    InAppWebViewPlatform.instance = previousPlatform;
  });

  Future<void> openDetail(
    WidgetTester tester, {
    SiteConfig? siteConfig,
    String? description,
    SiteFeatures features = const SiteFeatures(
      supportDownload: false,
      supportCollection: false,
    ),
    TargetPlatform platform = TargetPlatform.iOS,
  }) async {
    if (siteConfig != null) {
      await tester.runAsync(() => ApiService.instance.getAdapter(siteConfig));
    }
    await tester.pumpWidget(
      Provider<StorageService>.value(
        value: storage,
        child: MaterialApp(
          theme: ThemeData(platform: platform),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => TorrentDetailPage(
                      torrentItem: TorrentItem(
                        id: '42',
                        name: '测试种子',
                        smallDescr: '',
                        discount: DiscountType.free,
                        tags: const [TagType.fourK],
                        discountEndTime: null,
                        downloadUrl: '',
                        description: description,
                        seeders: 0,
                        leechers: 0,
                        sizeBytes: 0,
                        createdDate: DateTime(2026),
                        imageList: const [],
                        cover: '',
                      ),
                      siteFeatures: features,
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

  Future<void> swipeBack(WidgetTester tester) async {
    await tester.dragFrom(const Offset(1, 200), const Offset(650, 0));
    await tester.pumpAndSettle();
  }

  SiteConfig webSite({bool nativeDetail = false}) => SiteConfig(
    id: 'back-test',
    name: '测试站点',
    baseUrl: 'https://example.invalid',
    siteType: SiteType.nexusphpweb,
    features: SiteFeatures(nativeDetail: nativeDetail),
  );

  for (final width in [360.0, 1000.0]) {
    testWidgets('详情摘要与操作布局 ${width}px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      addTearDown(tester.view.reset);
      await openDetail(
        tester,
        siteConfig: webSite(nativeDetail: true),
        description: '<p>种子描述</p>',
        features: const SiteFeatures(),
      );
      await tester.pumpAndSettle();
      expect(find.text('FREE'), findsOneWidget);
      expect(find.text('4K'), findsOneWidget);
      expect(find.text('评论'), findsNothing);
      final download = tester.getCenter(find.text('下载'));
      final favorite = tester.getCenter(find.text('收藏'));
      final intro = tester.getTopLeft(find.text('影片简介'));
      if (width <= 768) {
        expect(download.dy, favorite.dy);
        expect(download.dy, lessThan(intro.dy));
      } else {
        expect(download.dy, lessThan(favorite.dy));
        expect(download.dx, lessThan(intro.dx));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('iOS 详情加载失败时左边缘右滑返回列表', (tester) async {
    await openDetail(tester);
    expect(find.textContaining('加载失败:'), findsOneWidget);
    expect(find.text('下载'), findsNothing);
    expect(find.text('收藏'), findsNothing);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 原生详情左边缘右滑返回列表', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(nativeDetail: true),
      description: '<p>种子描述</p>',
    );
    await tester.pumpAndSettle();
    expect(find.text('种子描述', findRichText: true), findsOneWidget);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 侧滑跟随手指且取消后仍可再次返回', (tester) async {
    await openDetail(tester, siteConfig: webSite());
    final controller = webViewPlatform.controller;
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final gesture = await tester.startGesture(const Offset(1, 200));
    await gesture.moveBy(const Offset(30, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(120, 0));
    await tester.pump();
    expect(navigator.userGestureInProgress, isTrue);
    expect(tester.getTopLeft(find.byType(Scaffold).last).dx, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 200));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsOneWidget);
    expect(controller.stopLoadingCalls, 0);
    expect(controller.loadUrls, isEmpty);

    await swipeBack(tester);

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(controller.goBackCalls, 0);
    // 详情页不再内联加载站点网页，退出时没有网页需要停载/清理。
    expect(controller.stopLoadingCalls, 0);
    expect(controller.loadUrls, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 不再内联加载站点网页：侧滑直接退出且无网页调用', (tester) async {
    await openDetail(tester, siteConfig: webSite());
    expect(find.byType(InAppWebView), findsNothing);
    final controller = webViewPlatform.controller;

    await swipeBack(tester);

    expect(find.text('种子列表'), findsOneWidget);
    expect(controller.canGoBackCalls, 0);
    expect(controller.goBackCalls, 0);
    expect(controller.stopLoadingCalls, 0);
    expect(controller.loadUrls, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('iOS 导航栏返回直接退出网页详情', (tester) async {
    await openDetail(tester, siteConfig: webSite());

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(webViewPlatform.controller.canGoBackCalls, 0);
    expect(webViewPlatform.controller.goBackCalls, 0);
    expect(webViewPlatform.controller.stopLoadingCalls, 0);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('Android 系统返回直接退出详情（不再有内联网页历史）', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(),
      platform: TargetPlatform.android,
    );
    final controller = webViewPlatform.controller;

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(TorrentDetailPage), findsNothing);
    expect(find.text('种子列表'), findsOneWidget);
    expect(controller.goBackCalls, 0);
    expect(controller.stopLoadingCalls, 0);
    expect(controller.loadUrls, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('详情页操作收进摘要卡，不再保留悬浮气泡按钮', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(),
      features: const SiteFeatures(),
    );

    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.text('下载'), findsOneWidget);
    expect(find.text('收藏'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  Future<void> withPendingDetail(
    WidgetTester tester,
    Future<void> Function() body,
  ) async {
    final client = _PendingHttpClient();
    final previousOverrides = HttpOverrides.current;
    HttpOverrides.global = _PendingHttpOverrides(client);
    try {
      await body();
    } finally {
      client.request.completeError(const SocketException('测试请求结束'));
      // Dio 的错误拦截器通过事件队列逐层传播，清空其零延时任务。
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
      HttpOverrides.global = previousOverrides;
    }
  }

  testWidgets('iOS 详情请求未完成时仍可侧滑退出', (tester) async {
    await withPendingDetail(tester, () async {
      await openDetail(
        tester,
        siteConfig: SiteConfig(
          id: 'loading-test',
          name: '加载中站点',
          baseUrl: 'https://example.invalid',
          siteType: SiteType.nexusphp,
        ),
      );
      expect(find.byKey(const ValueKey('detail-skeleton')), findsOneWidget);
      expect(find.byType(TorrentDetailSkeleton), findsOneWidget);

      // 全屏骨架屏：内容卡撑到正文区域底部，不再只在顶部露出两张小卡。
      final skeleton = find.byKey(const ValueKey('detail-skeleton'));
      final skeletonRect = tester.getRect(skeleton);
      final screenHeight =
          tester.view.physicalSize.height / tester.view.devicePixelRatio;
      expect(skeletonRect.width, greaterThan(0));
      expect(skeletonRect.bottom, closeTo(screenHeight, 1));
      expect(tester.takeException(), isNull);

      await swipeBack(tester);

      expect(find.byType(TorrentDetailPage), findsNothing);
      expect(find.text('种子列表'), findsOneWidget);
    });
    expect(tester.takeException(), isNull);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('详情加载骨架在 ${width.toInt()}dp 铺满且不溢出', (tester) async {
      const height = 800.0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      addTearDown(tester.view.reset);
      await withPendingDetail(tester, () async {
        await openDetail(
          tester,
          siteConfig: SiteConfig(
            id: 'loading-$width',
            name: '加载中站点',
            baseUrl: 'https://example.invalid',
            siteType: SiteType.nexusphp,
          ),
        );
        final skeletonFinder = find.byKey(const ValueKey('detail-skeleton'));
        expect(skeletonFinder, findsOneWidget);
        final rect = tester.getRect(skeletonFinder);
        // 小屏正文占满屏宽；大屏减去固定侧边栏宽度。
        final expectedLeft = width > 768
            ? (width >= 1120 ? 188.0 : 166.0)
            : 0.0;
        expect(rect.left, closeTo(expectedLeft, 1));
        expect(rect.right, closeTo(width, 1));
        expect(rect.bottom, closeTo(height, 1));
        // 骨架内容卡一直铺到页面底部附近。
        final cards = find.descendant(
          of: skeletonFinder,
          matching: find.byType(Card),
        );
        expect(cards, findsNWidgets(2));
        final verticalPadding = width > 768 ? 16.0 : 8.0;
        expect(
          tester.getRect(cards.at(1)).bottom,
          closeTo(height - verticalPadding, 1),
        );
        expect(tester.takeException(), isNull);
      });
    });
  }
}

class _TestWebViewPlatform extends InAppWebViewPlatform {
  final controller = _TestWebViewController();
  _TestWebViewWidget? webView;

  @override
  PlatformInAppWebViewWidget createPlatformInAppWebViewWidget(
    PlatformInAppWebViewWidgetCreationParams params,
  ) => webView = _TestWebViewWidget(params, controller);
}

class _TestWebViewWidget extends PlatformInAppWebViewWidget {
  final _TestWebViewController controller;
  bool created = false;

  _TestWebViewWidget(super.params, this.controller) : super.implementation();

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
}

class _TestWebViewController extends PlatformInAppWebViewController {
  bool hasHistory = true;
  int canGoBackCalls = 0;
  int goBackCalls = 0;
  int stopLoadingCalls = 0;
  final List<String> loadUrls = [];

  _TestWebViewController()
    : super.implementation(
        const PlatformInAppWebViewControllerCreationParams(id: 1),
      );

  @override
  Future<bool> canGoBack() async {
    canGoBackCalls++;
    return hasHistory;
  }

  @override
  Future<void> goBack() async => goBackCalls++;

  @override
  Future<void> stopLoading() async => stopLoadingCalls++;

  @override
  Future<void> loadUrl({
    required URLRequest urlRequest,
    Uri? iosAllowingReadAccessTo,
    WebUri? allowingReadAccessTo,
  }) async => loadUrls.add(urlRequest.url.toString());
}

class _PendingHttpOverrides extends HttpOverrides {
  final _PendingHttpClient client;
  _PendingHttpOverrides(this.client);

  @override
  HttpClient createHttpClient(SecurityContext? context) => client;
}

class _PendingHttpClient implements HttpClient {
  final request = Completer<HttpClientRequest>();

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) => request.future;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
