import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/pages/free_center_page.dart';
import 'package:pt_mate/services/free_center_service.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:pt_mate/widgets/pigeon_notice.dart';

FreePromotionItem _item({
  required String id,
  required String name,
  required String siteId,
  required String siteName,
  required DiscountType discount,
  int seeders = 10,
  int sizeBytes = 1024,
  DateTime? created,
  Duration endsIn = const Duration(hours: 3, minutes: 30),
}) {
  final site = SiteConfig(
    id: siteId,
    name: siteName,
    baseUrl: 'https://$siteId.example/',
    features: const SiteFeatures(showCover: false, lazyCover: false),
  );
  return FreePromotionItem(
    torrent: TorrentItem(
      id: id,
      name: name,
      smallDescr: '',
      discount: discount,
      discountEndTime: DateTime.now().add(endsIn),
      downloadUrl: 'https://example.com/dl/$id',
      detailUrl: 'https://example.com/detail/$id',
      seeders: seeders,
      leechers: 1,
      sizeBytes: sizeBytes,
      createdDate: created ?? DateTime(2026, 12, 20),
      imageList: const [],
      cover: '',
      tags: const [],
    ),
    siteName: siteName,
    siteId: siteId,
    siteConfig: site,
  );
}

List<FreePromotionItem> _sampleItems() => [
  _item(
    id: 'a',
    name: 'alpha 电影',
    siteId: 's1',
    siteName: '站点甲',
    discount: DiscountType.free,
    seeders: 50,
    sizeBytes: 1024,
    endsIn: const Duration(hours: 3, minutes: 30),
  ),
  _item(
    id: 'b',
    name: 'beta 剧集',
    siteId: 's1',
    siteName: '站点甲',
    discount: DiscountType.twoXFree,
    seeders: 10,
    sizeBytes: 2048,
    endsIn: const Duration(hours: 1, minutes: 30),
  ),
  _item(
    id: 'c',
    name: 'gamma 折扣',
    siteId: 's2',
    siteName: '站点乙',
    discount: DiscountType.percent50,
    seeders: 99,
    sizeBytes: 512,
    endsIn: const Duration(minutes: 30),
  ),
  _item(
    id: 'd',
    name: 'delta 动画',
    siteId: 's2',
    siteName: '站点乙',
    discount: DiscountType.free,
    seeders: 5,
    sizeBytes: 3072,
    endsIn: const Duration(hours: 5, minutes: 30),
  ),
];

void _seed(
  List<FreePromotionItem> items, {
  Map<String, String> errors = const {},
}) {
  FreeCenterService.instance.debugSeedCache(
    FreeCenterCache(
      items: items,
      errors: errors,
      totalSites: 2,
      successSites: 2 - errors.length,
      fetchedAt: DateTime.now(),
    ),
  );
}

Widget _app() {
  final storage = StorageService.instance;
  return MultiProvider(
    providers: [
      Provider<StorageService>.value(value: storage),
      ChangeNotifierProvider<DisplaySettingsManager>(
        create: (_) => DisplaySettingsManager(storage),
      ),
    ],
    child: MaterialApp(
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: PigeonPalette.ink),
        scaffoldBackgroundColor: const Color(0xfffff6e9),
      ),
      home: const FreeCenterPage(),
    ),
  );
}

Future<void> _pumpPage(
  WidgetTester tester, {
  required double width,
  List<FreePromotionItem>? items,
  Map<String, String> errors = const {},
}) async {
  _seed(items ?? _sampleItems(), errors: errors);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 852);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app());
  await tester.pumpAndSettle();
}

void _expectPillTextNotTruncated(
  WidgetTester tester,
  Finder pill,
  String label,
) {
  final textFinder = find.descendant(of: pill, matching: find.text(label));
  expect(textFinder, findsOneWidget);
  final paragraph = tester.renderObject<RenderParagraph>(textFinder);
  expect(paragraph.didExceedMaxLines, isFalse, reason: '$label 被截断了');
  final rect = tester.getRect(textFinder);
  final pillRect = tester.getRect(pill);
  expect(rect.left, greaterThanOrEqualTo(pillRect.left));
  expect(rect.right, lessThanOrEqualTo(pillRect.right));
}

const _filterKeys = [
  'free-type-filter',
  'free-site-filter',
  'free-sort-filter',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
  });

  tearDown(() {
    FreeCenterService.instance.debugSeedCache(null);
  });

  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('免费中心使用信鸽页头与统一 32dp 筛选胶囊且窄屏不溢出 $width', (tester) async {
      await _pumpPage(tester, width: width);

      final header = find.byType(PigeonHeader);
      expect(header, findsOneWidget);
      expect(
        find.descendant(of: header, matching: find.text('免费中心')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('free-refresh')).hitTestable(),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      final finders = [
        for (final key in _filterKeys) find.byKey(ValueKey(key)),
      ];
      final rects = <Rect>[];
      for (final finder in finders) {
        expect(finder, findsOneWidget);
        expect(finder.hitTestable(), findsOneWidget);
        final rect = tester.getRect(finder);
        rects.add(rect);
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.height, 32);
      }
      for (var i = 1; i < rects.length; i++) {
        expect(rects[i].center.dy, closeTo(rects[0].center.dy, 1));
        expect(rects[i - 1].right, lessThanOrEqualTo(rects[i].left));
      }

      _expectPillTextNotTruncated(
        tester,
        find.byKey(const ValueKey('free-type-filter')),
        '仅免费',
      );
      _expectPillTextNotTruncated(
        tester,
        find.byKey(const ValueKey('free-site-filter')),
        '全部站点',
      );
      _expectPillTextNotTruncated(
        tester,
        find.byKey(const ValueKey('free-sort-filter')),
        '排序',
      );

      // 默认仅显示下载免费类促销，折扣种子被过滤。
      expect(find.text('alpha 电影'), findsOneWidget);
      expect(find.text('beta 剧集'), findsOneWidget);
      expect(find.text('delta 动画'), findsOneWidget);
      expect(find.text('gamma 折扣'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('促销类型下拉可切换为含折扣', (tester) async {
    await _pumpPage(tester, width: 393);
    expect(find.text('gamma 折扣'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('free-type-filter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('free-type-option-free')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('free-type-option-discount')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('free-type-option-discount')));
    await tester.pumpAndSettle();

    expect(find.text('gamma 折扣'), findsOneWidget);
    expect(find.textContaining('共 4 条促销'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('站点下拉按站点过滤并保持菜单选中标记', (tester) async {
    await _pumpPage(tester, width: 393);

    await tester.tap(find.byKey(const ValueKey('free-site-filter')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('free-site-option-all')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('free-site-option-s2')));
    await tester.pumpAndSettle();

    expect(find.text('alpha 电影'), findsNothing);
    expect(find.text('beta 剧集'), findsNothing);
    expect(find.text('delta 动画'), findsOneWidget);
    _expectPillTextNotTruncated(
      tester,
      find.byKey(const ValueKey('free-site-filter')),
      '站点乙',
    );
    expect(find.textContaining('共 1 条促销'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('排序下拉切换为做种数后按做种数降序', (tester) async {
    await _pumpPage(tester, width: 393);

    // 默认按剩余时间升序：beta(1.5h) → alpha(3.5h) → delta(5.5h)
    expect(
      tester.getTopLeft(find.text('beta 剧集')).dy,
      lessThan(tester.getTopLeft(find.text('alpha 电影')).dy),
    );
    expect(
      tester.getTopLeft(find.text('alpha 电影')).dy,
      lessThan(tester.getTopLeft(find.text('delta 动画')).dy),
    );

    await tester.tap(find.byKey(const ValueKey('free-sort-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('free-sort-option-seeders')));
    await tester.pumpAndSettle();

    // 做种数降序：alpha(50) → beta(10) → delta(5)
    expect(
      tester.getTopLeft(find.text('alpha 电影')).dy,
      lessThan(tester.getTopLeft(find.text('beta 剧集')).dy),
    );
    expect(
      tester.getTopLeft(find.text('beta 剧集')).dy,
      lessThan(tester.getTopLeft(find.text('delta 动画')).dy),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('徽章显示倒计时，抓取失败站点以信鸽提示呈现并可关闭', (tester) async {
    await _pumpPage(tester, width: 360, errors: const {'s1': 'timeout'});

    expect(find.textContaining('FREE 3h'), findsOneWidget);
    expect(find.byType(PigeonNotice), findsOneWidget);
    expect(find.text('1 个站点抓取失败'), findsOneWidget);

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(PigeonNotice), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('无促销时展示信鸽空态', (tester) async {
    await _pumpPage(tester, width: 320, items: const []);

    expect(find.byKey(const ValueKey('free-empty-state')), findsOneWidget);
    expect(find.text('暂无促销种子'), findsOneWidget);
    expect(find.textContaining('共 0 条促销'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('筛选后无结果展示对应空态', (tester) async {
    await _pumpPage(
      tester,
      width: 320,
      items: [
        _item(
          id: 'only-discount',
          name: '仅折扣种子',
          siteId: 's1',
          siteName: '站点甲',
          discount: DiscountType.percent50,
        ),
      ],
    );

    expect(find.byKey(const ValueKey('free-empty-state')), findsOneWidget);
    expect(find.text('当前筛选下暂无结果'), findsOneWidget);
    expect(find.text('仅折扣种子'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏长站点名在筛选胶囊内省略不溢出', (tester) async {
    await _pumpPage(
      tester,
      width: 320,
      items: [
        _item(
          id: 'long',
          name: '长站点种子',
          siteId: 'long-site',
          siteName: '一个非常非常长的站点名称用来测试省略',
          discount: DiscountType.free,
        ),
      ],
    );

    await tester.tap(find.byKey(const ValueKey('free-site-filter')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('free-site-option-long-site')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final pill = find.byKey(const ValueKey('free-site-filter'));
    expect(tester.getRect(pill).right, lessThanOrEqualTo(320));
    final label = find.descendant(
      of: pill,
      matching: find.text('一个非常非常长的站点名称用来测试省略'),
    );
    expect(label, findsOneWidget);
    expect(
      tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
