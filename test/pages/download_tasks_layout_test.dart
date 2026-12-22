import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';
import 'package:pt_mate/services/downloader/downloader_models.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

DownloadTask _task({
  required String hash,
  required String name,
  String state = DownloadTaskState.uploading,
  String category = '',
  List<String> tags = const [],
  double progress = 1.0,
}) {
  return DownloadTask(
    hash: hash,
    name: name,
    state: state,
    size: 1024,
    progress: progress,
    dlspeed: 0,
    upspeed: 0,
    eta: 0,
    category: category,
    tags: tags,
    completionOn: 0,
    contentPath: '/downloads/$name',
    addedOn: 0,
    amountLeft: 0,
    ratio: 1.0,
    timeActive: 0,
    uploaded: 0,
  );
}

final _sampleTasks = [
  _task(hash: 'a', name: 'BLM-001 合集', category: '本子', tags: ['COSH']),
  _task(
    hash: 'b',
    name: '风景壁纸',
    category: 'photos',
    tags: ['摄影'],
    state: DownloadTaskState.pausedUP,
  ),
  _task(hash: 'c', name: 'ASMR 音频', category: '', tags: ['COSH']),
  _task(hash: 'd', name: 'BLM-002 合集', category: '本子'),
];

const _qbConfigsJson = [
  {
    'id': 'q1',
    'name': 'qb',
    'type': 'qbittorrent',
    'config': {
      'host': '127.0.0.1',
      'port': 8080,
      'username': 'admin',
      'password': 'pass',
    },
  },
];

/// 以已配置 qBittorrent（支持标签，4 个筛选控件齐全）的状态打开下载管理页。
Future<void> _pumpPage(
  WidgetTester tester, {
  required double width,
  List<DownloadTask>? tasks,
}) async {
  SharedPreferences.setMockInitialValues({
    'downloader.configs': jsonEncode(_qbConfigsJson),
    'downloader.defaultId': 'q1',
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 852);
  addTearDown(tester.view.reset);
  // 用空密码让页面停留在本页配置（不触发真实下载器请求），
  // 同时保留 _supportsTags 为 true 的 qBittorrent 配置。
  await StorageService.instance.runWithLegacySecureValues(
    {'downloader.password.q1': ''},
    () async {
      await tester.pumpWidget(
        MaterialApp(home: DownloadTasksPage(initialTasks: tasks)),
      );
      await tester.pumpAndSettle();
    },
  );
}

const _filterKeys = [
  'download-category-filter',
  'download-tag-filter',
  'download-status-filter',
  'download-sort-filter',
];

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

void _expectAllFourVisibleInRow(WidgetTester tester, double width) {
  final finders = [for (final key in _filterKeys) find.byKey(ValueKey(key))];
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
  // 四个胶囊（分类/标签/状态/排序）高度一致，都收在同一尺寸档
  expect(rects.map((r) => r.height).toSet(), {32});
  // 四个控件同处一行、顺序固定、互不重叠
  for (var i = 1; i < rects.length; i++) {
    expect(rects[i].center.dy, closeTo(rects[0].center.dy, 1));
    expect(rects[i - 1].right, lessThanOrEqualTo(rects[i].left));
  }
}

void main() {
  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('下载器信息留在页头，搜索与刷新并排，排序移入筛选栏 $width', (tester) async {
      await _pumpPage(tester, width: width);
      final header = find.byType(PigeonHeader);
      final refresh = find.widgetWithText(FilledButton, '刷新');
      final sort = find.byKey(const ValueKey('download-sort-filter'));
      final searchField = find.byType(TextField);
      expect(
        find.descendant(of: header, matching: find.text('下载器设置')),
        findsOneWidget,
      );
      expect(refresh.hitTestable(), findsOneWidget);
      expect(find.descendant(of: header, matching: refresh), findsNothing);
      expect(
        tester.getCenter(refresh).dy,
        closeTo(tester.getCenter(searchField).dy, 1),
      );
      expect(
        tester.getTopLeft(refresh).dx,
        greaterThan(tester.getTopRight(searchField).dx),
      );
      // 排序不再是搜索栏里的 FilledButton，而是移到了下一行的筛选栏里
      expect(find.widgetWithText(FilledButton, '排序'), findsNothing);
      expect(sort, findsOneWidget);
      expect(
        find.descendant(of: sort, matching: find.text('排序')),
        findsOneWidget,
      );
      expect(
        tester.getCenter(sort).dy,
        greaterThan(tester.getCenter(refresh).dy),
      );
      await tester.enterText(searchField, '测试任务');
      await tester.pumpAndSettle();
      expect(find.byTooltip('清除搜索').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('筛选栏与下方任务列表之间留有明显间距 $width', (tester) async {
      await _pumpPage(tester, width: width, tasks: _sampleTasks);
      // 测试环境用空密码停留在配置提示，先把提示关掉，让筛选栏直接衔接列表。
      final noticeClose = find.byTooltip('关闭');
      if (noticeClose.evaluate().isNotEmpty) {
        await tester.tap(noticeClose.first);
        await tester.pumpAndSettle();
      }
      final pillsBottom = _filterKeys
          .map((key) => tester.getRect(find.byKey(ValueKey(key))).bottom)
          .reduce(math.max);
      final listTop = tester.getRect(find.byType(DownloadTaskList)).top;
      final gap = listTop - pillsBottom;
      expect(gap, greaterThanOrEqualTo(8), reason: '筛选栏与列表间距过小');
      expect(gap, lessThanOrEqualTo(16), reason: '筛选栏与列表间距过大');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('分类、标签、状态筛选与排序同排全部可见可点，不溢出不截断 $width', (tester) async {
      await _pumpPage(tester, width: width, tasks: _sampleTasks);

      // 无需横向滚动：四个控件直接在同一行内可见可点
      _expectAllFourVisibleInRow(tester, width);
      final category = find.byKey(const ValueKey('download-category-filter'));
      final tag = find.byKey(const ValueKey('download-tag-filter'));
      final status = find.byKey(const ValueKey('download-status-filter'));
      final sort = find.byKey(const ValueKey('download-sort-filter'));
      _expectPillTextNotTruncated(tester, category, '分类');
      _expectPillTextNotTruncated(tester, tag, '标签');
      _expectPillTextNotTruncated(tester, sort, '排序');
      final statusLabel = find.descendant(
        of: status,
        matching: find.text('全部'),
      );
      expect(statusLabel, findsOneWidget);
      _expectPillTextNotTruncated(tester, status, '全部');
      // 状态筛选合并为单个下拉控件，不再是一排独立的 ChoiceChip
      expect(find.byType(ChoiceChip), findsNothing);
      // 仅显示活跃开关已移入设置页，下载管理页不再出现
      expect(find.text('仅显示活跃'), findsNothing);
      expect(tester.takeException(), isNull);

      // 分类：下拉菜单展示全部分类（含「全部」与「未分类」）
      await tester.tap(category);
      await tester.pumpAndSettle();
      expect(find.text('本子 (2)'), findsOneWidget);
      expect(find.text('photos (1)'), findsOneWidget);
      expect(find.text('未分类 (1)'), findsOneWidget);
      // 选中最长的「未分类」后菜单收起，仍不截断、四控件依然同排
      await tester.tap(
        find.byKey(const ValueKey('download-category-option-uncategorized')),
      );
      await tester.pumpAndSettle();
      _expectAllFourVisibleInRow(tester, width);
      _expectPillTextNotTruncated(tester, category, '未分类');
      expect(find.text('ASMR 音频'), findsOneWidget);
      expect(find.text('BLM-001 合集'), findsNothing);

      // 标签：下拉菜单展示全部标签，可选中并清空
      await tester.tap(tag);
      await tester.pumpAndSettle();
      expect(find.text('COSH (2)'), findsOneWidget);
      expect(find.text('摄影 (1)'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('download-tag-option-COSH')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('download-tag-option-all')));
      await tester.pumpAndSettle();
      _expectAllFourVisibleInRow(tester, width);
      _expectPillTextNotTruncated(tester, tag, '标签');

      // 状态：可点并切换到 3 字标签「做种中」，三字标签不被截断
      await tester.tap(status);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('download-status-option-uploading')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('download-status-option-uploading')),
      );
      await tester.pumpAndSettle();
      _expectAllFourVisibleInRow(tester, width);
      _expectPillTextNotTruncated(tester, status, '做种中');
      expect(
        find.descendant(of: status, matching: find.text('做种中')),
        findsOneWidget,
      );

      // 排序：可点并切换排序字段
      await tester.tap(sort);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('download-sort-field-dlSpeed')),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(const ValueKey('download-sort-field-dlSpeed')),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('download-sort-field-dlSpeed')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('分类下拉展示全部分类与未分类，并可筛出未分类任务', (tester) async {
    await _pumpPage(tester, width: 393, tasks: _sampleTasks);
    expect(find.text('BLM-001 合集'), findsOneWidget);
    expect(find.text('ASMR 音频'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('download-category-filter')));
    await tester.pumpAndSettle();
    // 全部 + 任务里出现的每个分类 + 未分类
    expect(
      find.byKey(const ValueKey('download-category-option-all')),
      findsOneWidget,
    );
    expect(find.text('本子 (2)'), findsOneWidget);
    expect(find.text('photos (1)'), findsOneWidget);
    expect(find.text('未分类 (1)'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('download-category-option-uncategorized')),
    );
    await tester.pumpAndSettle();
    // 菜单选中后自动收起，无需再点「应用」
    expect(
      find.byKey(const ValueKey('download-category-option-uncategorized')),
      findsNothing,
    );

    // 分类过滤逻辑保持不变：只保留未分类任务
    expect(find.text('ASMR 音频'), findsOneWidget);
    expect(find.text('BLM-001 合集'), findsNothing);
    expect(find.text('风景壁纸'), findsNothing);
    final category = find.byKey(const ValueKey('download-category-filter'));
    _expectPillTextNotTruncated(tester, category, '未分类');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分类下拉在全部任务都有分类时也保留未分类入口', (tester) async {
    await _pumpPage(
      tester,
      width: 393,
      tasks: [_task(hash: 'x', name: '仅分类任务', category: '本子')],
    );
    await tester.tap(find.byKey(const ValueKey('download-category-filter')));
    await tester.pumpAndSettle();
    expect(find.text('本子 (1)'), findsOneWidget);
    expect(find.text('未分类 (0)'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('状态筛选通过单个下拉控件切换，过滤选项与选中态一致', (tester) async {
    await _pumpPage(tester, width: 393, tasks: _sampleTasks);

    final status = find.byKey(const ValueKey('download-status-filter'));
    final trigger = find.descendant(of: status, matching: find.text('全部'));
    expect(trigger, findsOneWidget);

    await tester.tap(status);
    await tester.pumpAndSettle();
    for (final filter in TaskFilter.values) {
      expect(
        find.byKey(ValueKey('download-status-option-${filter.name}')),
        findsOneWidget,
      );
    }
    // 当前选中项带勾，其余不带
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('download-status-option-all')),
        matching: find.byType(PigeonCheck),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('download-status-option-uploading')),
        matching: find.byType(PigeonCheck),
      ),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey('download-status-option-uploading')),
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: status, matching: find.text('做种中')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 再次打开，选中态跟随到「做种中」，并可切回「全部」
    await tester.tap(status);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('download-status-option-uploading')),
        matching: find.byType(PigeonCheck),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('download-status-option-all')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: status, matching: find.text('全部')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('排序下拉保留原字段与升降序选项，选中态跟随切换', (tester) async {
    await _pumpPage(tester, width: 393, tasks: _sampleTasks);

    final sort = find.byKey(const ValueKey('download-sort-filter'));
    await tester.tap(sort);
    await tester.pumpAndSettle();

    const fields = [
      SortField.addedOn,
      SortField.completionOn,
      SortField.dlSpeed,
      SortField.upSpeed,
      SortField.ratio,
      SortField.size,
      SortField.progress,
      SortField.name,
    ];
    for (final field in fields) {
      expect(
        find.byKey(ValueKey('download-sort-field-${field.name}')),
        findsOneWidget,
      );
    }
    expect(
      find.byKey(const ValueKey('download-sort-order-asc')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('download-sort-order-desc')),
      findsOneWidget,
    );
    expect(find.text('升序'), findsOneWidget);
    expect(find.text('降序'), findsOneWidget);
    // 默认选中「添加时间」与「降序」
    Finder check(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(PigeonCheck),
    );
    expect(check('download-sort-field-addedOn'), findsOneWidget);
    expect(check('download-sort-field-dlSpeed'), findsNothing);
    expect(check('download-sort-order-desc'), findsOneWidget);
    expect(check('download-sort-order-asc'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('download-sort-field-dlSpeed')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('download-sort-field-dlSpeed')),
      findsNothing,
    );

    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(check('download-sort-field-dlSpeed'), findsOneWidget);
    expect(check('download-sort-field-addedOn'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('download-sort-order-asc')));
    await tester.pumpAndSettle();

    await tester.tap(sort);
    await tester.pumpAndSettle();
    expect(check('download-sort-order-asc'), findsOneWidget);
    expect(check('download-sort-order-desc'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('分类、标签下拉与排序下拉共用同款菜单样式和选中态', (tester) async {
    await _pumpPage(tester, width: 393, tasks: _sampleTasks);
    final category = find.byKey(const ValueKey('download-category-filter'));
    final tag = find.byKey(const ValueKey('download-tag-filter'));
    final sort = find.byKey(const ValueKey('download-sort-filter'));

    // 分类、标签、排序都是 MenuAnchor 下拉菜单，不再弹底部面板。
    for (final trigger in [category, tag, sort]) {
      expect(
        find.ancestor(of: trigger, matching: find.byType(MenuAnchor)),
        findsOneWidget,
      );
    }
    expect(find.byType(BottomSheet), findsNothing);

    MenuStyle menuStyleOf(Finder trigger) => tester
        .widget<MenuAnchor>(
          find.ancestor(of: trigger, matching: find.byType(MenuAnchor)),
        )
        .style!;
    final sortMenuStyle = menuStyleOf(sort);
    for (final trigger in [category, tag]) {
      final style = menuStyleOf(trigger);
      expect(style.padding?.resolve({}), sortMenuStyle.padding?.resolve({}));
      expect(
        style.backgroundColor?.resolve({}),
        sortMenuStyle.backgroundColor?.resolve({}),
      );
      expect(style.shape?.resolve({}), sortMenuStyle.shape?.resolve({}));
      expect(
        style.minimumSize?.resolve({}),
        sortMenuStyle.minimumSize?.resolve({}),
      );
      expect(
        style.maximumSize?.resolve({}),
        sortMenuStyle.maximumSize?.resolve({}),
      );
    }

    Map<String, Object?> optionStyle(String key) {
      final style = tester
          .widget<MenuItemButton>(find.byKey(ValueKey(key)))
          .style!;
      return {
        'foreground': style.foregroundColor?.resolve({}),
        'background': style.backgroundColor?.resolve({}),
        'padding': style.padding?.resolve({}),
        'minimumSize': style.minimumSize?.resolve({}),
        'shape': style.shape?.resolve({}),
      };
    }

    Finder checkIn(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(PigeonCheck),
    );

    // 排序下拉作为基准：默认选中「添加时间」，记下选中/未选中两项样式。
    await tester.tap(sort);
    await tester.pumpAndSettle();
    final sortSelectedStyle = optionStyle('download-sort-field-addedOn');
    final sortUnselectedStyle = optionStyle('download-sort-field-dlSpeed');
    expect(checkIn('download-sort-field-addedOn'), findsOneWidget);
    await tester.tap(sort);
    await tester.pumpAndSettle();

    // 分类：默认选中「全部」，选中项带金色底与勾，样式与排序一致。
    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(optionStyle('download-category-option-all'), sortSelectedStyle);
    expect(optionStyle('download-category-option-本子'), sortUnselectedStyle);
    expect(checkIn('download-category-option-all'), findsOneWidget);
    expect(checkIn('download-category-option-本子'), findsNothing);

    // 分类保持单选：点选「本子」后仅保留本子任务，勾选跟随切换。
    await tester.tap(find.byKey(const ValueKey('download-category-option-本子')));
    await tester.pumpAndSettle();
    expect(find.text('BLM-001 合集'), findsOneWidget);
    expect(find.text('BLM-002 合集'), findsOneWidget);
    expect(find.text('ASMR 音频'), findsNothing);
    await tester.tap(category);
    await tester.pumpAndSettle();
    expect(checkIn('download-category-option-本子'), findsOneWidget);
    expect(checkIn('download-category-option-all'), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('download-category-option-all')),
    );
    await tester.pumpAndSettle();
    expect(find.text('ASMR 音频'), findsOneWidget);

    // 标签：默认选中「全部」；点选后勾选跟随，多选面板保持展开。
    await tester.tap(tag);
    await tester.pumpAndSettle();
    expect(optionStyle('download-tag-option-all'), sortSelectedStyle);
    expect(optionStyle('download-tag-option-COSH'), sortUnselectedStyle);
    expect(checkIn('download-tag-option-all'), findsOneWidget);
    expect(checkIn('download-tag-option-COSH'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('download-tag-option-COSH')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('download-tag-option-COSH')),
      findsOneWidget,
    );
    expect(checkIn('download-tag-option-COSH'), findsOneWidget);
    expect(checkIn('download-tag-option-all'), findsNothing);
    expect(find.text('BLM-001 合集'), findsOneWidget);
    expect(find.text('ASMR 音频'), findsOneWidget);
    expect(find.text('风景壁纸'), findsNothing);
    expect(find.text('BLM-002 合集'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('download-tag-option-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('download-tag-option-all')), findsNothing);
    expect(find.text('BLM-002 合集'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('标签多选支持连续勾选、显示数量并在全选时折叠为全部', (tester) async {
    await _pumpPage(
      tester,
      width: 393,
      tasks: [
        _task(hash: '1', name: '甲任务', tags: ['A']),
        _task(hash: '2', name: '乙任务', tags: ['B']),
        _task(hash: '3', name: '丙任务', tags: ['C']),
        _task(hash: '4', name: '丁任务'),
      ],
    );
    final tag = find.byKey(const ValueKey('download-tag-filter'));
    Finder check(String key) => find.descendant(
      of: find.byKey(ValueKey(key)),
      matching: find.byType(PigeonCheck),
    );

    await tester.tap(tag);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('download-tag-option-A')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('download-tag-option-B')));
    await tester.pumpAndSettle();

    // 连续勾选后菜单仍展开，命中任一标签即保留。
    expect(check('download-tag-option-A'), findsOneWidget);
    expect(check('download-tag-option-B'), findsOneWidget);
    expect(check('download-tag-option-C'), findsNothing);
    expect(find.text('甲任务'), findsOneWidget);
    expect(find.text('乙任务'), findsOneWidget);
    expect(find.text('丙任务'), findsNothing);
    expect(find.text('丁任务'), findsNothing);
    expect(
      find.descendant(of: tag, matching: find.text('2 个标签')),
      findsOneWidget,
    );

    // 全部标签都被选中等价于不限标签：折叠为空集，无标签任务也恢复显示。
    await tester.tap(find.byKey(const ValueKey('download-tag-option-C')));
    await tester.pumpAndSettle();
    expect(check('download-tag-option-all'), findsOneWidget);
    expect(check('download-tag-option-A'), findsNothing);
    expect(find.text('丙任务'), findsOneWidget);
    expect(find.text('丁任务'), findsOneWidget);
    expect(find.descendant(of: tag, matching: find.text('标签')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('download-tag-option-all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('download-tag-option-all')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 360.0, 393.0]) {
    testWidgets('分类/标签下拉不被 160dp 上限硬裁切，长名称完整显示或单行省略 $width', (tester) async {
      const longCategory = '动画电影高清收藏';
      const longTag = '这是一个很长的标签名字测试';
      const overlongTag = 'a-very-long-tag-name-that-should-ellipsize';
      await _pumpPage(
        tester,
        width: width,
        tasks: [
          _task(
            hash: 'a',
            name: '长名称任务',
            category: longCategory,
            tags: [longTag, '短标签', overlongTag],
          ),
          _task(hash: 'b', name: '普通任务', category: '本子', tags: ['短标签']),
        ],
      );

      // 四个筛选菜单都必须关闭横向无约束，MenuStyle 的最小/最大宽度
      // 才会作用在面板本身，而不是把超宽内容在面板边缘直接裁掉。
      final anchors = <MenuAnchor>[];
      for (final key in _filterKeys) {
        final pill = find.byKey(ValueKey(key));
        final anchor = find.ancestor(
          of: pill,
          matching: find.byType(MenuAnchor),
        );
        expect(anchor, findsOneWidget);
        anchors.add(tester.widget<MenuAnchor>(anchor));
      }
      for (final anchor in anchors) {
        expect(anchor.crossAxisUnconstrained, isFalse);
        expect(
          anchor.style!.minimumSize!.resolve({})!.width,
          closeTo(132, .01),
        );
        expect(
          anchor.style!.maximumSize!.resolve({})!.width,
          greaterThanOrEqualTo(160),
        );
      }

      Finder itemOf(String key) => find.byKey(ValueKey(key));

      void expectItemInsideScreen(Finder item) {
        final rect = tester.getRect(item);
        expect(rect.left, greaterThanOrEqualTo(0), reason: '$item 越出左侧');
        expect(rect.right, lessThanOrEqualTo(width), reason: '$item 越出右侧');
        expect(rect.height, closeTo(48, .5));
      }

      void expectSingleLineEllipsis(Text textWidget, String label) {
        expect(textWidget.maxLines, 1);
        expect(textWidget.overflow, TextOverflow.ellipsis);
        expect(textWidget.data, label);
      }

      Map<String, double> optionWidths(Iterable<String> keys) => {
        for (final key in keys) key: tester.getRect(itemOf(key)).width,
      };

      // —— 分类：最长分类名完整显示，面板可超过旧的 160dp 上限，且不越屏 ——
      await tester.tap(find.byKey(const ValueKey('download-category-filter')));
      await tester.pumpAndSettle();
      const categoryKeys = [
        'download-category-option-all',
        'download-category-option-$longCategory',
        'download-category-option-本子',
        'download-category-option-uncategorized',
      ];
      for (final key in categoryKeys) {
        expectItemInsideScreen(itemOf(key));
      }
      final categoryWidths = optionWidths(categoryKeys);
      // 同一面板里所有选项等宽，且比旧 160dp 上限下的可用宽度更宽
      expect(categoryWidths.values.toSet().length, 1);
      expect(categoryWidths.values.first, greaterThan(160 - 12));
      final longCategoryText = tester.widget<Text>(
        find.descendant(
          of: itemOf('download-category-option-$longCategory'),
          matching: find.text('$longCategory (1)'),
        ),
      );
      expectSingleLineEllipsis(longCategoryText, '$longCategory (1)');
      final longCategoryParagraph = tester.renderObject<RenderParagraph>(
        find.text('$longCategory (1)'),
      );
      expect(
        longCategoryParagraph.didExceedMaxLines,
        isFalse,
        reason: '长分类名不应被截断',
      );
      final longCategoryTextRect = tester.getRect(
        find.text('$longCategory (1)'),
      );
      final longCategoryItemRect = tester.getRect(
        itemOf('download-category-option-$longCategory'),
      );
      expect(
        longCategoryTextRect.left,
        greaterThanOrEqualTo(longCategoryItemRect.left),
      );
      expect(
        longCategoryTextRect.right,
        lessThanOrEqualTo(longCategoryItemRect.right),
      );
      await tester.tapAt(Offset(width / 2, 820));
      await tester.pumpAndSettle();

      // —— 标签：长标签名完整显示，超长标签单行省略，不硬裁切、不越屏 ——
      await tester.tap(find.byKey(const ValueKey('download-tag-filter')));
      await tester.pumpAndSettle();
      final tagKeys = [
        'download-tag-option-all',
        'download-tag-option-$longTag',
        'download-tag-option-短标签',
        'download-tag-option-$overlongTag',
      ];
      for (final key in tagKeys) {
        expectItemInsideScreen(itemOf(key));
      }
      final tagWidths = optionWidths(tagKeys);
      expect(tagWidths.values.toSet().length, 1);
      expect(tagWidths.values.first, greaterThan(160 - 12));
      // 超长标签受屏幕宽度限制（不超过 最大宽度），且不会把菜单撑出屏幕
      final maxMenuWidth = (width - 32).clamp(132.0, 280.0).toDouble();
      expect(tagWidths.values.first, lessThanOrEqualTo(maxMenuWidth - 12 + .5));
      final longTagText = tester.widget<Text>(
        find.descendant(
          of: itemOf('download-tag-option-$longTag'),
          matching: find.text('$longTag (1)'),
        ),
      );
      expectSingleLineEllipsis(longTagText, '$longTag (1)');
      expect(
        tester
            .renderObject<RenderParagraph>(find.text('$longTag (1)'))
            .didExceedMaxLines,
        isFalse,
        reason: '长标签名不应被截断',
      );
      final overlongText = tester.widget<Text>(
        find.descendant(
          of: itemOf('download-tag-option-$overlongTag'),
          matching: find.text('$overlongTag (1)'),
        ),
      );
      expectSingleLineEllipsis(overlongText, '$overlongTag (1)');
      final overlongParagraph = tester.renderObject<RenderParagraph>(
        find.text('$overlongTag (1)'),
      );
      expect(
        overlongParagraph.didExceedMaxLines,
        isTrue,
        reason: '超长标签应单行省略而不是硬裁切',
      );
      final overlongTextRect = tester.getRect(find.text('$overlongTag (1)'));
      final overlongItemRect = tester.getRect(
        itemOf('download-tag-option-$overlongTag'),
      );
      expect(
        overlongTextRect.left,
        greaterThanOrEqualTo(overlongItemRect.left),
      );
      expect(overlongTextRect.right, lessThanOrEqualTo(overlongItemRect.right));
      await tester.tapAt(Offset(width / 2, 820));
      await tester.pumpAndSettle();

      // —— 状态/排序短菜单也统一到 132dp 面板宽度，四个下拉视觉一致 ——
      for (final (pillKey, itemKey) in [
        ('download-status-filter', 'download-status-option-all'),
        ('download-sort-filter', 'download-sort-field-addedOn'),
      ]) {
        await tester.tap(find.byKey(ValueKey(pillKey)));
        await tester.pumpAndSettle();
        expectItemInsideScreen(itemOf(itemKey));
        expect(
          tester.getRect(itemOf(itemKey)).width,
          closeTo(132 - 12, .5),
          reason: '$pillKey 下拉宽度应统一为最小宽度 132',
        );
        await tester.tapAt(Offset(width / 2, 820));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
