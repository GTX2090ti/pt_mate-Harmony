import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/torrent_detail_page.dart';
import 'package:pt_mate/widgets/pigeon_floating_actions.dart';
import 'package:pt_mate/widgets/torrent_text_contrast.dart';
import 'package:pt_mate/services/api/api_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/torrent_detail_skeleton.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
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
    Brightness brightness = Brightness.light,
    ImageProvider? cover,
    String subtitle = '',
    String title = '测试种子',
    bool collected = false,
    SiteFeatures features = const SiteFeatures(
      supportDownload: false,
      supportCollection: false,
    ),
    TargetPlatform platform = TargetPlatform.iOS,
    DetailActionsMode? actionsMode,
  }) async {
    if (siteConfig != null) {
      await tester.runAsync(() => ApiService.instance.getAdapter(siteConfig));
    }
    if (actionsMode != null) {
      await storage.saveDetailActionsMode(actionsMode);
    }
    final app = MaterialApp(
      theme: ThemeData(
        platform: platform,
        brightness: brightness,
        cardTheme: brightness == Brightness.dark
            ? const CardThemeData(color: Color(0xff1c2452))
            : null,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push<void>(
              MaterialPageRoute<void>(
                builder: (_) => TorrentDetailPage(
                  torrentItem: TorrentItem(
                    id: '42',
                    collection: collected,
                    name: title,
                    smallDescr: subtitle,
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
                    cover: cover == null
                        ? ''
                        : 'https://example.invalid/cover.png',
                  ),
                  coverProvider: cover,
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
    );
    await tester.pumpWidget(
      actionsMode == null
          ? Provider<StorageService>.value(value: storage, child: app)
          : MultiProvider(
              providers: [
                Provider<StorageService>.value(value: storage),
                ChangeNotifierProvider(
                  create: (_) => DisplaySettingsManager(storage),
                ),
              ],
              child: app,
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

  const surface = Color(0xff1c2452);
  double contrast(Color color) =>
      (color.computeLuminance() + .05) / (surface.computeLuminance() + .05);

  test('夜间 BBCode 修正黑色和深蓝色，保留明亮文字与字重', () {
    final tag = DetailColorTag(surface);
    TextStyle styled(String hex) => tag.transformStyle(
      const TextStyle(fontWeight: FontWeight.bold),
      {hex: ''},
    );
    expect(contrast(styled('#000000').color!), greaterThanOrEqualTo(4.5));
    expect(contrast(styled('#000080').color!), greaterThanOrEqualTo(4.5));
    expect(styled('#000080').fontWeight, FontWeight.bold);
    expect(styled('#ffff00').color, const Color(0xffffff00));
  });

  for (final appearance in PigeonTheme.values) {
    testWidgets('${appearance.label}次操作悬浮按钮与卡片底色区分，按下时降低阴影', (tester) async {
      final manager = ThemeManager(storage);
      addTearDown(manager.dispose);
      await tester.pump();
      await manager.select(appearance);
      final theme = appearance == PigeonTheme.moon
          ? manager.darkTheme
          : manager.lightTheme;
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            floatingActionButton: PigeonFloatingAction(
              label: '评论',
              icon: Icons.chat_bubble_outline,
              onPressed: () {},
            ),
          ),
        ),
      );
      final button = find.byType(OutlinedButton);
      final material = find.descendant(
        of: button,
        matching: find.byType(Material),
      );
      final surface = tester.widget<Material>(material);
      expect(surface.color, isNot(theme.colorScheme.surfaceContainerLowest));
      expect(surface.shadowColor!.a, greaterThan(0));
      expect(surface.elevation, greaterThan(0));
      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<Material>(material).elevation,
        lessThan(surface.elevation),
      );
      await gesture.up();
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('详情 HTML 文字对比度与自带背景 ${brightness.name}', (tester) async {
      await openDetail(
        tester,
        siteConfig: webSite(nativeDetail: true),
        brightness: brightness,
        description:
            '<p style="color:black">黑色</p><p style="background-color:transparent;color:#111111">透明底</p>'
            '<p><font color="#000080">深蓝</font></p>'
            '<p><span style="color:rgb(30,30,30)">深灰</span></p>'
            '<p style="color:#ffff00">亮黄</p>'
            '<div style="background-color:white"><p style="color:#000000">白底黑字</p></div>',
      );
      await tester.pumpAndSettle();
      Color textColor(String label) {
        final rich = tester.widget<RichText>(
          find.byWidgetPredicate(
            (w) => w is RichText && w.text.toPlainText() == label,
          ),
        );
        Color? color;
        rich.text.visitChildren((span) {
          if (span.toPlainText() == label) color = span.style?.color ?? color;
          return true;
        });
        return color ?? rich.text.style!.color!;
      }

      if (brightness == Brightness.dark) {
        for (final label in ['黑色', '深蓝', '深灰', '透明底']) {
          expect(
            contrast(textColor(label)),
            greaterThanOrEqualTo(4.5),
            reason: label,
          );
        }
      } else {
        expect(textColor('黑色'), Colors.black);
        expect(textColor('深蓝'), const Color(0xff000080));
      }
      expect(textColor('亮黄'), const Color(0xffffff00));
      expect(textColor('白底黑字'), Colors.black);
    });
  }

  for (final width in [360.0, 1000.0]) {
    for (final imageWidth in [160, 90, 60]) {
      testWidgets('详情封面 ${imageWidth}x90 与完整标题 ${width}px', (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 760);
        addTearDown(tester.view.reset);
        final provider = MemoryImage(Uint8List(1));
        final frame = (await tester.runAsync(
          () => createTestImage(width: imageWidth, height: 90),
        ))!;
        imageCache.putIfAbsent(
          provider,
          () => OneFrameImageStreamCompleter(
            Future.value(ImageInfo(image: frame)),
          ),
        );
        final subtitle = '国英双语音轨 简繁中文字幕 ' * 12;
        final title =
            'Blue Planet II S01 2017 2160p UHD BluRay HDR10 HEVC DTS-HD MA 5.1';
        await openDetail(
          tester,
          siteConfig: webSite(nativeDetail: true),
          description: '<p>种子描述</p>',
          features: const SiteFeatures(),
          cover: provider,
          subtitle: subtitle,
          title: title,
        );
        await tester.pumpAndSettle();
        final photo = find.image(provider);
        final bounds = tester.getRect(photo);
        final heading = tester.getRect(find.text(title));
        expect(tester.widget<Text>(find.text(title)).maxLines, isNull);
        expect(tester.widget<Text>(find.text(subtitle)).maxLines, isNull);
        final download = tester.getCenter(
          find.descendant(
            of: find.byType(PigeonFloatingActions),
            matching: find.byIcon(Icons.download_outlined),
          ),
        );
        final favorite = tester.getCenter(find.byIcon(Icons.favorite_border));
        if (width <= 768) {
          expect(download.dx, favorite.dx);
          expect(download.dy, greaterThan(favorite.dy));
        } else {
          expect(download.dy, favorite.dy);
          expect(download.dx, greaterThan(favorite.dx));
        }
        if (imageWidth > 90) {
          expect(bounds.width / bounds.height, closeTo(16 / 9, .01));
          expect(tester.widget<Image>(photo).fit, BoxFit.contain);

          expect(
            tester.getTopLeft(find.text('影片简介')).dx,
            lessThan(bounds.center.dx),
          );
          if (width <= 768) {
            expect(heading.top, greaterThan(bounds.bottom));
          } else {
            expect(heading.left, greaterThan(bounds.right));
            expect(download.dx, greaterThan(bounds.right));
          }
        } else {
          expect(heading.left, greaterThan(bounds.right));
        }
        expect(tester.takeException(), isNull);
      });
    }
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
      expect(find.byIcon(Icons.chat_bubble_outline), findsNothing);
      final small = width <= 768;
      for (final label in ['下载', '收藏']) {
        expect(
          small ? find.byTooltip(label) : find.text(label),
          findsOneWidget,
        );
        if (small) expect(find.text(label), findsNothing);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('详情悬浮操作与评论定位 ${width}px', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 760);
      addTearDown(tester.view.reset);
      await openDetail(
        tester,
        siteConfig: webSite(nativeDetail: true),
        description: List.filled(50, '<p>种子描述</p>').join(),
        features: const SiteFeatures(supportCommentDetail: true),
        collected: true,
        brightness: Brightness.dark,
      );
      await tester.pumpAndSettle();
      final small = width <= 768;
      Finder action(String label) =>
          small ? find.byTooltip(label) : find.text(label);
      final comment = action('评论');
      final favorite = action('取消收藏');
      final download = action('下载');
      expect(find.byIcon(Icons.favorite), findsOneWidget);
      final first = tester.getRect(comment);
      final second = tester.getRect(favorite);
      final last = tester.getRect(download);
      if (small) {
        expect(first.size, const Size.square(48));
        expect(first.right, second.right);
        expect(first.bottom, lessThan(second.top));
        expect(second.bottom, lessThan(last.top));
      } else {
        expect(first.center.dy, second.center.dy);
        expect(first.right, lessThan(second.left));
        expect(second.right, lessThan(last.left));
      }
      expect(last.right, greaterThan(width - 50));
      expect(last.bottom, greaterThan(710));
      final heading = find.textContaining('用户评论');
      expect(tester.getTopLeft(heading).dy, greaterThan(760));
      final actions = find.byType(PigeonFloatingActions);
      final center = Offset(width * .6, 450);
      await tester.dragFrom(center, const Offset(0, -220));
      await tester.pumpAndSettle();
      expect(actions, findsNothing);
      await tester.dragFrom(center, const Offset(0, 100));
      await tester.pumpAndSettle();
      expect(actions, findsOneWidget);
      await tester.tap(comment);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(heading).dy, lessThan(first.top));
      expect(tester.getRect(comment), first);
      expect(tester.getRect(download), last);
    });
  }

  testWidgets('内嵌按钮模式恢复摘要卡里的旧版下载按钮且不显示悬浮操作', (tester) async {
    await openDetail(
      tester,
      siteConfig: webSite(nativeDetail: true),
      description: '<p>种子描述</p>',
      features: const SiteFeatures(),
      actionsMode: DetailActionsMode.inline,
    );
    await tester.pumpAndSettle();
    expect(find.byType(PigeonFloatingActions), findsNothing);
    expect(find.widgetWithText(FilledButton, '下载'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '收藏'), findsOneWidget);
  });

  testWidgets('iOS 详情加载失败时左边缘右滑返回列表', (tester) async {
    await openDetail(tester);
    expect(find.textContaining('加载失败:'), findsOneWidget);
    expect(find.byType(PigeonFloatingActions), findsNothing);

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
