import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final width in [320.0, 393.0, 769.0, 1280.0]) {
    testWidgets('下载器信息留在页头，搜索与刷新并排，排序移入筛选栏 $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
      await tester.pumpAndSettle();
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

  for (final width in [320.0, 393.0, 769.0, 1280.0]) {
    testWidgets('分类、状态筛选与排序同处一行且尺寸一致，窄屏不溢出 $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
      await tester.pumpAndSettle();

      final category = find.byKey(const ValueKey('download-category-filter'));
      final status = find.byKey(const ValueKey('download-status-filter'));
      final sort = find.byKey(const ValueKey('download-sort-filter'));
      final statusLabel = find.descendant(
        of: status,
        matching: find.text('全部'),
      );
      expect(category.hitTestable(), findsOneWidget);
      expect(status.hitTestable(), findsOneWidget);
      expect(statusLabel, findsOneWidget);
      expect(sort, findsOneWidget);
      // 状态筛选合并为单个下拉控件，不再是一排独立的 ChoiceChip
      expect(find.byType(ChoiceChip), findsNothing);
      // 仅显示活跃开关已移入设置页，下载管理页不再出现
      expect(find.text('仅显示活跃'), findsNothing);
      expect(tester.takeException(), isNull);
      // 分类、状态、排序统一为 40 dp 胶囊：同高、同宽、同中线
      expect(tester.getSize(category), tester.getSize(status));
      expect(tester.getSize(sort), tester.getSize(category));
      expect(tester.getSize(category).height, 40);
      expect(
        tester.getCenter(category).dy,
        closeTo(tester.getCenter(status).dy, 1),
      );
      expect(
        tester.getCenter(sort).dy,
        closeTo(tester.getCenter(status).dy, 1),
      );
      expect(
        tester.getTopLeft(category).dx,
        lessThan(tester.getTopLeft(status).dx),
      );
      expect(
        tester.getTopLeft(status).dx,
        lessThan(tester.getTopLeft(sort).dx),
      );
      // 窄屏时排序可能滚出可视区，横向滚动后仍可点击
      await tester.ensureVisible(sort);
      await tester.pumpAndSettle();
      expect(sort.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('状态筛选通过单个下拉控件切换，过滤选项与选中态一致', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
    await tester.pumpAndSettle();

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
    SharedPreferences.setMockInitialValues({});
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
    await tester.pumpAndSettle();

    final sort = find.byKey(const ValueKey('download-sort-filter'));
    await tester.ensureVisible(sort);
    await tester.pumpAndSettle();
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
}
