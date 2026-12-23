import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/models/home_search_request.dart';
import 'package:pt_mate/pages/aggregate_search_page.dart';
import 'package:pt_mate/providers/aggregate_search_provider.dart';
import 'package:pt_mate/services/aggregate_search_service.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:pt_mate/widgets/pigeon_filter_capsule.dart';
import 'package:pt_mate/widgets/torrent_list_item.dart';
import 'package:pt_mate/widgets/torrent_swipe_actions.dart';
import 'package:pt_mate/widgets/tag_filter_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _configs = [
  AggregateSearchConfig(id: 'test-strategy', name: '测试策略'),
  AggregateSearchConfig(id: 'backup-strategy', name: '备用策略'),
];

class _CachedSiteStorage implements StorageService {
  List<SiteConfig>? sites;

  @override
  List<SiteConfig>? get siteConfigsCache => sites;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({
      StorageKeys.aggregateSearchSettings: jsonEncode(
        const AggregateSearchSettings(searchConfigs: _configs).toJson(),
      ),
      StorageKeys.siteConfigs: jsonEncode(
        const [
          SiteConfig(id: 'site-a', name: '站点 A', baseUrl: 'https://a.example'),
          SiteConfig(id: 'site-b', name: '站点 B', baseUrl: 'https://b.example'),
        ].map((site) => site.toJson()).toList(),
      ),
    });
    StorageService.instance.resetForTest();
  });

  testWidgets('submitted request starts search and summary delegates to home', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service, keyword: '电影');

    expect(service.invocations.single.keyword, '电影');
    expect(service.invocations.single.configId, 'test-strategy');
    expect(find.text('测试策略 · 电影'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(find.byType(ExpansionTile), findsNothing);
    expect(find.byType(TagFilterBar), findsOneWidget);
    expect(find.byTooltip('排序'), findsOneWidget);
    final sort = tester.widget<PopupMenuButton<String>>(
      find.byKey(const ValueKey('aggregate-search-sort')),
    );
    expect(sort.enabled, isFalse);
    final sortCapsule = tester.widget<PigeonFilterCapsule>(
      find.descendant(
        of: find.byKey(const ValueKey('aggregate-search-sort')),
        matching: find.byType(PigeonFilterCapsule),
      ),
    );
    expect(sortCapsule.icon, Icons.sort);
    expect(sortCapsule.label, '排序');
    // 聚合筛选行的标签/免费/排序等分铺满同一行。
    expect(find.byType(PigeonFilterCapsule), findsNWidgets(3));
    final filterRowRect = tester.getRect(
      find.byKey(const ValueKey('aggregate-search-filters')),
    );
    final widths = <double>{};
    for (final key in [
      'tag-filter-trigger',
      'aggregate-search-free-filter',
      'aggregate-search-sort',
    ]) {
      final size = tester.getSize(find.byKey(ValueKey(key)));
      expect(size.height, 44);
      widths.add(size.width);
    }
    expect(widths, hasLength(1));
    expect(widths.single, closeTo((filterRowRect.width - 16) / 3, 0.01));

    await tester.tap(find.byKey(const ValueKey('aggregate-search-summary')));
    await tester.pump();
    expect(harness.currentState!.searchPanelOpenCount, 1);
    expect(service.invocations, hasLength(1));
    service.invocations.single.complete();
    await _finishNotifications(tester);
  });

  testWidgets('聚合列表按所属站点限制快捷滑动能力', (tester) async {
    const sites = [
      SiteConfig(
        id: 'site-a',
        name: '站点 A',
        baseUrl: 'https://a.example',
        features: SiteFeatures(supportCollection: false),
      ),
      SiteConfig(
        id: 'site-b',
        name: '站点 B',
        baseUrl: 'https://b.example',
        features: SiteFeatures(supportDownload: false),
      ),
    ];
    await StorageService.instance.saveTorrentSwipeMode(
      TorrentSwipeMode.swipeActions,
    );
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final storage = _CachedSiteStorage();
    await _pumpView(tester, provider, service, storage: storage);
    // 在结果到达前才加载站点，验证构建条目时使用最新缓存。
    storage.sites = sites;
    service.invocations.single.complete(
      items: [
        _resultItem(siteId: 'site-a', torrentId: '1', name: '种子 A'),
        _resultItem(siteId: 'site-b', torrentId: '1', name: '种子 B'),
      ],
    );
    await _finishNotifications(tester);
    final actions = tester
        .widgetList<TorrentSwipeActions>(find.byType(TorrentSwipeActions))
        .toList();
    expect(actions, hasLength(2));
    expect(actions[0].onCollection, isNull);
    expect(actions[0].onDownload, isNotNull);
    expect(actions[1].onCollection, isNotNull);
    expect(actions[1].onDownload, isNull);
  });

  testWidgets('only a new request sequence starts a replacement search', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service);

    harness.currentState!.rebuild();
    await tester.pump();
    expect(service.invocations, hasLength(1));

    harness.currentState!.submit(keyword: '', strategyId: 'backup-strategy');
    await tester.pump();
    expect(service.invocations, hasLength(2));
    expect(service.invocations.first.cancelToken!.isCancelled, isTrue);
    expect(service.invocations.last.keyword, '');
    expect(service.invocations.last.configId, 'backup-strategy');
    expect(provider.selectedStrategy, 'backup-strategy');
    service.invocations.last.complete();
    service.invocations.first.complete();
    await _finishNotifications(tester);
  });

  testWidgets('partial failures use a compact banner and bottom sheet', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    service.invocations.single.complete(
      errors: {'site-a': '网络请求超时: 连接超时', 'site-b': 'timeout'},
    );
    await _finishNotifications(tester);

    expect(find.text('2 个站点未响应'), findsOneWidget);
    expect(find.text('网络请求超时: 连接超时'), findsNothing);
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('aggregate-search-error-sheet')),
      findsOneWidget,
    );
    expect(find.text('连接超时'), findsNWidgets(2));
    expect(find.text('重试 2 个站点'), findsOneWidget);
  });

  testWidgets('default sorting displays each completed site immediately', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    final item = _resultItem(siteId: 'site-a', torrentId: '1', name: '即时结果');
    service.invocations.single.emit([item]);
    await tester.pump();
    expect(provider.searching, isTrue);
    expect(find.text('即时结果'), findsOneWidget);
    service.invocations.single.complete(items: [item]);
    await _finishNotifications(tester);
    expect(provider.searching, isFalse);
    expect(provider.searchResults, [item]);
  });

  testWidgets('non-default sorting waits for final globally sorted results', (
    tester,
  ) async {
    final provider = AggregateSearchProvider()..setSortBy('size');
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    final small = _resultItem(siteId: 'site-a', torrentId: '1', name: '小种子');
    final large = _resultItem(
      siteId: 'site-b',
      torrentId: '2',
      name: '大种子',
      sizeBytes: 4096,
    );
    service.invocations.single.emit([small]);
    await tester.pump();
    expect(provider.searchResults, isEmpty);
    service.invocations.single.complete(items: [small, large]);
    await _finishNotifications(tester);
    expect(provider.searchResults, [large, small]);
  });

  testWidgets('late results from a replaced search are ignored', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service);
    harness.currentState!.submit(keyword: '新关键词');
    await tester.pump();
    final stale = _resultItem(siteId: 'site-a', torrentId: '1', name: '旧结果');
    final current = _resultItem(siteId: 'site-b', torrentId: '2', name: '新结果');
    service.invocations.first.emit([stale]);
    service.invocations.last.emit([current]);
    await tester.pump();
    expect(find.text('旧结果'), findsNothing);
    expect(find.text('新结果'), findsOneWidget);
    service.invocations.last.complete(items: [current]);
    service.invocations.first.complete(items: [stale]);
    await _finishNotifications(tester);
    expect(provider.searchResults, [current]);
  });

  testWidgets('stopping keeps results that were already displayed', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    final item = _resultItem(siteId: 'site-a', torrentId: '1', name: '停止前结果');
    service.invocations.single.emit([item]);
    await tester.pump();
    await tester.tap(find.text('停止'));
    await tester.pump();
    expect(service.invocations.single.cancelToken!.isCancelled, isTrue);
    expect(find.text('停止前结果'), findsOneWidget);
    service.invocations.single.complete(items: [item]);
    await _finishNotifications(tester);
    expect(provider.searchResults, [item]);
  });

  testWidgets('exit keeps the mounted view but ignores late search callbacks', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service);
    final before = _resultItem(siteId: 'site-a', torrentId: '1', name: '已有结果');
    final after = _resultItem(siteId: 'site-b', torrentId: '2', name: '退出后结果');
    service.invocations.single.emit([before]);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('aggregate-search-exit')));
    await tester.pump();
    expect(harness.currentState!.active, isFalse);
    expect(harness.currentState!.viewKey.currentState, isNotNull);
    expect(service.invocations.single.cancelToken!.isCancelled, isTrue);
    expect(provider.searching, isFalse);
    service.invocations.single.emit([after]);
    service.invocations.single.progress();
    service.invocations.single.complete(items: [before, after]);
    await _finishNotifications(tester);
    expect(provider.searchResults, [before]);
    expect(provider.searchProgress, isNull);
    expect(find.textContaining('搜索完成：'), findsNothing);
  });

  testWidgets('scrolling hides filters while the summary remains visible', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    service.invocations.single.complete(
      items: List.generate(
        40,
        (index) => _resultItem(
          siteId: 'site-a',
          torrentId: '$index',
          name: '种子 $index',
        ),
      ),
    );
    await _finishNotifications(tester);
    final visibility = find.byKey(
      const ValueKey('aggregate-search-filter-visibility'),
    );
    expect(tester.widget<Align>(visibility).heightFactor, 1);
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.widget<Align>(visibility).heightFactor, 0);
    expect(find.text('返回当前站点').hitTestable(), findsOneWidget);
    expect(
      find.byKey(const ValueKey('aggregate-search-summary')).hitTestable(),
      findsOneWidget,
    );
    await tester.drag(find.byType(ListView).first, const Offset(0, 250));
    await tester.pumpAndSettle();
    expect(tester.widget<Align>(visibility).heightFactor, greaterThan(0));
  });

  testWidgets('disposing a view cancels its search token', (tester) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service);
    await tester.pumpWidget(const SizedBox());
    expect(service.invocations.single.cancelToken!.isCancelled, isTrue);
    expect(provider.searching, isFalse);
    service.invocations.single.complete();
    await tester.pump();
  });

  testWidgets('same torrent ID in two sites can be selected independently', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service);
    final first = _resultItem(
      siteId: 'site-a',
      torrentId: '1',
      name: '站点 A 结果',
    );
    final second = _resultItem(
      siteId: 'site-b',
      torrentId: '1',
      name: '站点 B 结果',
    );
    service.invocations.single.complete(items: [first, second]);
    await _finishNotifications(tester);
    expect(find.byKey(ValueKey(first.identity)), findsOneWidget);
    expect(find.byKey(ValueKey(second.identity)), findsOneWidget);

    await tester.longPress(find.byKey(ValueKey(first.identity)));
    await tester.pump();
    expect(find.text('下载 (1)'), findsOneWidget);
    final rows = tester.widgetList<TorrentListItem>(
      find.byType(TorrentListItem),
    );
    expect(rows.where((row) => row.isSelected), hasLength(1));
    await tester.tap(find.text('站点 B 结果'));
    await tester.pump();
    expect(find.text('下载 (2)'), findsOneWidget);
    harness.currentState!.viewKey.currentState!.cancelSelection();
    await tester.pump();
    expect(harness.currentState!.selectionMode, isFalse);
    expect(find.text('下载 (2)'), findsNothing);
  });

  testWidgets('retry retains good results and is cancelled when leaving', (
    tester,
  ) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    final harness = await _pumpView(tester, provider, service, keyword: '电影');
    final good = _resultItem(siteId: 'site-a', torrentId: '1', name: '成功站点结果');
    service.invocations.single.complete(
      items: [good],
      errors: {'site-b': '超时'},
    );
    await _finishNotifications(tester);
    await tester.tap(find.text('查看'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重试 1 个站点'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(service.invocations.last.targetSiteIds, {'site-b'});
    expect(service.invocations.last.keyword, '电影');
    expect(provider.searchResults, [good]);
    expect(harness.currentState!.searchAvailable, isFalse);
    harness.currentState!.exit();
    await tester.pump();
    expect(service.invocations.last.cancelToken!.isCancelled, isTrue);
    final late = _resultItem(siteId: 'site-b', torrentId: '2', name: '重试晚结果');
    service.invocations.last.emit([late]);
    service.invocations.last.complete(items: [late]);
    await _finishNotifications(tester);
    expect(provider.searchResults, [good]);
    expect(provider.searchErrors, {'site-b': '超时'});
    expect(harness.currentState!.searchAvailable, isTrue);
  });

  testWidgets('聚合搜索标签筛选为排序式下拉菜单并支持多选包含筛选', (tester) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service, keyword: '电影');
    final both = _resultItem(
      siteId: 'site-a',
      torrentId: '1',
      name: 'HOT 中字资源',
      tags: const [TagType.hot, TagType.chinese],
    );
    final hotOnly = _resultItem(
      siteId: 'site-a',
      torrentId: '2',
      name: '仅 HOT 资源',
      tags: const [TagType.hot],
    );
    final chineseOnly = _resultItem(
      siteId: 'site-b',
      torrentId: '3',
      name: '仅中字资源',
      tags: const [TagType.chinese],
    );
    service.invocations.single.complete(items: [both, hotOnly, chineseOnly]);
    await _finishNotifications(tester);
    await tester.pump();

    final trigger = find.byKey(const ValueKey('tag-filter-trigger'));
    expect(provider.searchResults, hasLength(3));
    expect(trigger, findsOneWidget);
    expect(find.text('标签'), findsOneWidget);
    expect(find.byKey(const ValueKey('tag-filter-hot')), findsNothing);
    expect(tester.getSize(trigger).height, 44);

    Material materialOf(Finder finder) => tester.widget<Material>(
      find.descendant(of: finder, matching: find.byType(Material)).first,
    );
    final context = tester.element(trigger);
    final scheme = Theme.of(context).colorScheme;
    final triggerMaterial = materialOf(trigger);
    expect(triggerMaterial.shape, isA<StadiumBorder>());
    expect(
      (triggerMaterial.shape! as StadiumBorder).side.color,
      scheme.outlineVariant,
    );
    expect(triggerMaterial.color, scheme.surfaceContainerHighest);

    await tester.tap(trigger);
    await tester.pumpAndSettle();
    final hotPill = find.byKey(const ValueKey('tag-filter-hot'));
    final officialPill = find.byKey(const ValueKey('tag-filter-official'));
    final chinesePill = find.byKey(const ValueKey('tag-filter-chinese'));
    expect(hotPill, findsOneWidget);
    expect(officialPill, findsOneWidget);
    expect(chinesePill, findsOneWidget);
    Color dotColor(Finder option) => tester
        .widget<Icon>(
          find.descendant(of: option, matching: find.byIcon(Icons.circle)),
        )
        .color!;
    final hotDot = dotColor(hotPill);
    final officialDot = dotColor(officialPill);
    expect(hotDot, TagType.hot.color);
    expect(officialDot, TagType.official.color);
    expect(hotDot.r, greaterThan(hotDot.b));
    expect(officialDot.b, greaterThan(officialDot.r));

    await tester.tap(hotPill);
    await tester.pumpAndSettle();
    expect(provider.includedTags, {TagType.hot});
    expect(find.text('HOT 中字资源'), findsOneWidget);
    expect(find.text('仅 HOT 资源'), findsOneWidget);
    expect(find.text('仅中字资源'), findsNothing);
    expect(chinesePill, findsOneWidget);

    await tester.tap(chinesePill);
    await tester.pumpAndSettle();
    expect(provider.includedTags, {TagType.hot, TagType.chinese});
    expect(
      find.descendant(of: hotPill, matching: find.byType(PigeonCheck)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: chinesePill, matching: find.byType(PigeonCheck)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: trigger, matching: find.text('标签 (2)')),
      findsOneWidget,
    );
    expect(find.text('HOT 中字资源'), findsOneWidget);
    expect(find.text('仅 HOT 资源'), findsNothing);
    expect(find.text('仅中字资源'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('聚合搜索筛选行三个胶囊尺寸配色统一且选中态金色高亮', (tester) async {
    final provider = AggregateSearchProvider();
    final service = _FakeAggregateSearchService();
    await _pumpView(tester, provider, service, keyword: '电影');
    service.invocations.single.complete(
      items: [_resultItem(siteId: 'site-a', torrentId: '1', name: '资源')],
    );
    await _finishNotifications(tester);
    await tester.pump();

    final trigger = find.byKey(const ValueKey('tag-filter-trigger'));
    final free = find.byKey(const ValueKey('aggregate-search-free-filter'));
    final sort = find.byKey(const ValueKey('aggregate-search-sort'));
    expect(find.byType(PigeonFilterCapsule), findsNWidgets(3));
    expect(trigger, findsOneWidget);
    expect(free, findsOneWidget);
    expect(sort, findsOneWidget);

    Material materialOf(Finder finder) => tester.widget<Material>(
      find.descendant(of: finder, matching: find.byType(Material)).first,
    );
    StadiumBorder shapeOf(Finder finder) =>
        materialOf(finder).shape! as StadiumBorder;
    final scheme = Theme.of(tester.element(trigger)).colorScheme;
    // 三个胶囊按行宽等分铺满：等宽、等高、间距一致。
    final filterRowRect = tester.getRect(
      find.byKey(const ValueKey('aggregate-search-filters')),
    );
    final expectedWidth = (filterRowRect.width - 16) / 3;
    final triggerRect = tester.getRect(trigger);
    final freeRect = tester.getRect(free);
    final sortRect = tester.getRect(sort);
    expect(triggerRect.width, closeTo(expectedWidth, 0.01));
    expect(freeRect.width, closeTo(expectedWidth, 0.01));
    expect(sortRect.width, closeTo(expectedWidth, 0.01));
    expect(triggerRect.left, closeTo(filterRowRect.left, 0.01));
    expect(sortRect.right, closeTo(filterRowRect.right, 0.01));
    expect(freeRect.left - triggerRect.right, closeTo(8, 0.01));
    expect(sortRect.left - freeRect.right, closeTo(8, 0.01));
    for (final capsule in [trigger, free, sort]) {
      expect(tester.getSize(capsule).height, 44);
      expect(tester.getSize(capsule).width, expectedWidth);
      expect(materialOf(capsule).shape, isA<StadiumBorder>());
      final label = tester.widget<Text>(
        find.descendant(of: capsule, matching: find.byType(Text)),
      );
      expect(label.style?.fontSize, PigeonFilterCapsule.fontSize);
      expect(label.style?.fontWeight, FontWeight.w700);
      expect(materialOf(capsule).color, scheme.surfaceContainerHighest);
      expect(shapeOf(capsule).side.color, scheme.outlineVariant);
    }
    final centerY = tester.getCenter(trigger).dy;
    expect(tester.getCenter(free).dy, closeTo(centerY, 1));
    expect(tester.getCenter(sort).dy, closeTo(centerY, 1));

    // 「免费」作为开关筛选，选中态与标签触发器共用金色高亮。
    await tester.tap(free);
    await tester.pump();
    expect(provider.freeOnly, isTrue);
    expect(materialOf(free).color, PigeonPalette.gold);
    expect(shapeOf(free).side.color, PigeonPalette.ink.withValues(alpha: 0.28));
    expect(materialOf(trigger).color, scheme.surfaceContainerHighest);
    await tester.tap(free);
    await tester.pump();
    expect(provider.freeOnly, isFalse);
    expect(materialOf(free).color, scheme.surfaceContainerHighest);

    // 「排序」胶囊复用同一外观并保留原菜单行为，非默认排序时金色高亮。
    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(find.text('按大小排序'), findsOneWidget);
    await tester.tap(find.text('按大小排序'));
    await tester.pumpAndSettle();
    expect(provider.sortBy, 'size');
    expect(materialOf(sort).color, PigeonPalette.gold);
    expect(shapeOf(sort).side.color, PigeonPalette.ink.withValues(alpha: 0.28));
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 393.0]) {
    testWidgets('聚合搜索标签菜单在 ${width.toInt()}dp 宽下不溢出', (tester) async {
      final provider = AggregateSearchProvider();
      final service = _FakeAggregateSearchService();
      await _pumpView(tester, provider, service, keyword: '电影', width: width);
      // 空结果只验证筛选区在窄屏下的布局，不引入列表项自身的宽度约束。
      service.invocations.single.complete();
      await _finishNotifications(tester);

      expect(find.byType(TagFilterBar), findsOneWidget);
      expect(tester.takeException(), isNull);
      final trigger = find.byKey(const ValueKey('tag-filter-trigger'));
      final free = find.byKey(const ValueKey('aggregate-search-free-filter'));
      final sort = find.byKey(const ValueKey('aggregate-search-sort'));
      expect(trigger, findsOneWidget);
      expect(free, findsOneWidget);
      expect(sort, findsOneWidget);
      final filterRow = find.byKey(const ValueKey('aggregate-search-filters'));
      final rowRect = tester.getRect(filterRow);
      final triggerRect = tester.getRect(trigger);
      final freeRect = tester.getRect(free);
      final sortRect = tester.getRect(sort);
      // 三个胶囊按行宽等分铺满：等高、等宽、间距一致。
      final equalWidth = (rowRect.width - 16) / 3;
      for (final rect in [triggerRect, freeRect, sortRect]) {
        expect(rect.height, 44);
        expect(rect.width, closeTo(equalWidth, 0.01));
      }
      expect(freeRect.left - triggerRect.right, closeTo(8, 0.01));
      expect(sortRect.left - freeRect.right, closeTo(8, 0.01));
      expect(triggerRect.left, closeTo(rowRect.left, 0.01));
      expect(sortRect.right, closeTo(rowRect.right, 0.01));
      expect(rowRect.right, lessThanOrEqualTo(width));
      expect(find.byTooltip('排序'), findsOneWidget);

      await tester.tap(trigger);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tag-filter-hot')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('tag-filter-chinese')));
      await tester.pumpAndSettle();
      final optionRect = tester.getRect(
        find.byKey(const ValueKey('tag-filter-chinese')),
      );
      expect(optionRect.left, greaterThanOrEqualTo(0));
      expect(optionRect.right, lessThanOrEqualTo(width));
      expect(
        find.descendant(of: trigger, matching: find.text('标签 (2)')),
        findsOneWidget,
      );
      // 收起菜单后三个胶囊仍等分铺满、完整可见。
      await tester.tapAt(Offset(width / 2, 800));
      await tester.pumpAndSettle();
      final visibleSortRect = tester.getRect(sort);
      expect(visibleSortRect.left, greaterThanOrEqualTo(0));
      expect(visibleSortRect.right, lessThanOrEqualTo(width + 0.01));
      expect(tester.takeException(), isNull);
    });
  }
}

Future<GlobalKey<_HarnessState>> _pumpView(
  WidgetTester tester,
  AggregateSearchProvider provider,
  AggregateSearchService service, {
  String keyword = '',
  StorageService? storage,
  double width = 393,
}) async {
  tester.view.physicalSize = Size(width, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  provider.setSearchConfigs(_configs);
  provider.setLoading(false);
  final key = GlobalKey<_HarnessState>();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: provider),
        ChangeNotifierProvider(
          create: (_) => DisplaySettingsManager(StorageService.instance),
        ),
        Provider<StorageService>.value(
          value: storage ?? StorageService.instance,
        ),
      ],
      child: MaterialApp(
        home: _Harness(key: key, service: service, keyword: keyword),
      ),
    ),
  );
  await tester.pump();
  return key;
}

class _Harness extends StatefulWidget {
  const _Harness({super.key, required this.service, required this.keyword});
  final AggregateSearchService service;
  final String keyword;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  final viewKey = GlobalKey<AggregateSearchViewState>();
  late HomeSearchRequest request;
  bool active = true;
  bool selectionMode = false;
  bool searchAvailable = true;
  int searchPanelOpenCount = 0;

  @override
  void initState() {
    super.initState();
    request = HomeSearchRequest(
      mode: HomeSearchMode.aggregate,
      keyword: widget.keyword,
      strategyId: 'test-strategy',
    );
  }

  void rebuild() => setState(() {});

  void submit({String keyword = '', String strategyId = 'test-strategy'}) {
    setState(() {
      active = true;
      request = HomeSearchRequest(
        mode: HomeSearchMode.aggregate,
        keyword: keyword,
        strategyId: strategyId,
        sequence: request.sequence + 1,
      );
    });
  }

  void exit() {
    viewKey.currentState!.leaveAggregate();
    setState(() => active = false);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: IndexedStack(
      index: active ? 1 : 0,
      children: [
        const Center(child: Text('当前站点列表')),
        AggregateSearchView(
          key: viewKey,
          request: request,
          active: active,
          searchService: widget.service,
          onSearchRequested: () => searchPanelOpenCount++,
          onExitRequested: exit,
          onSelectionModeChanged: (value) => selectionMode = value,
          onSearchAvailabilityChanged: (value) => searchAvailable = value,
        ),
      ],
    ),
  );
}

Future<void> _finishNotifications(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 4));
  await tester.pump();
}

AggregateSearchResultItem _resultItem({
  required String siteId,
  required String torrentId,
  required String name,
  int sizeBytes = 1024,
  List<TagType> tags = const [],
}) => AggregateSearchResultItem(
  siteId: siteId,
  siteName: siteId,
  torrent: TorrentItem(
    id: torrentId,
    name: name,
    smallDescr: '',
    discountEndTime: null,
    downloadUrl: null,
    seeders: 1,
    leechers: 0,
    sizeBytes: sizeBytes,
    createdDate: DateTime(2026),
    imageList: const [],
    cover: '',
    tags: tags,
  ),
);

class _FakeAggregateSearchService implements AggregateSearchService {
  final List<_SearchInvocation> invocations = [];

  @override
  Future<AggregateSearchResult> performAggregateSearch({
    required String keyword,
    required String configId,
    required Function(AggregateSearchProgress) onProgress,
    int maxResultsPerSite = 30,
    AggregateSearchCancelToken? cancelToken,
    Set<String>? targetSiteIds,
    AggregateSearchSiteResultsCallback? onSiteResults,
  }) {
    final invocation = _SearchInvocation(
      keyword: keyword,
      configId: configId,
      onSiteResults: onSiteResults,
      onProgress: onProgress,
      cancelToken: cancelToken,
      targetSiteIds: targetSiteIds,
    );
    invocations.add(invocation);
    invocation.progress();
    return invocation.completer.future;
  }
}

class _SearchInvocation {
  _SearchInvocation({
    required this.keyword,
    required this.configId,
    required this.onSiteResults,
    required this.onProgress,
    required this.cancelToken,
    required this.targetSiteIds,
  });

  final String keyword;
  final String configId;
  final AggregateSearchSiteResultsCallback? onSiteResults;
  final Function(AggregateSearchProgress) onProgress;
  final AggregateSearchCancelToken? cancelToken;
  final Set<String>? targetSiteIds;
  final Completer<AggregateSearchResult> completer = Completer();

  void emit(List<AggregateSearchResultItem> items) =>
      onSiteResults?.call(items);
  void progress() => onProgress(
    const AggregateSearchProgress(totalSites: 2, completedSites: 0),
  );

  void complete({
    List<AggregateSearchResultItem> items = const [],
    Map<String, String> errors = const {},
  }) => completer.complete(
    AggregateSearchResult(
      items: items,
      errors: errors,
      totalSites: 2,
      successSites: 2 - errors.length,
    ),
  );
}
