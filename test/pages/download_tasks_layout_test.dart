import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:pt_mate/pages/download_tasks_page.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final width in [320.0, 393.0, 769.0, 1280.0]) {
    testWidgets('下载器信息留在页头，刷新与排序并排且样式统一 $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
      await tester.pumpAndSettle();
      final header = find.byType(PigeonHeader);
      final refresh = find.widgetWithText(FilledButton, '刷新');
      final sort = find.widgetWithText(FilledButton, '排序');
      expect(
        find.descendant(of: header, matching: find.text('下载器设置')),
        findsOneWidget,
      );
      expect(refresh.hitTestable(), findsOneWidget);
      expect(find.descendant(of: header, matching: refresh), findsNothing);
      expect(
        tester.getCenter(refresh).dy,
        closeTo(tester.getCenter(find.byType(TextField)).dy, 1),
      );
      expect(tester.getCenter(refresh).dy, tester.getCenter(sort).dy);
      expect(
        tester.getTopLeft(refresh).dx,
        greaterThan(tester.getTopRight(sort).dx),
      );
      expect(tester.getSize(refresh), tester.getSize(sort));
      await tester.enterText(find.byType(TextField), '测试任务');
      await tester.pumpAndSettle();
      expect(find.byTooltip('清除搜索').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final width in [320.0, 393.0, 769.0, 1280.0]) {
    testWidgets('分类排在状态筛选前且尺寸一致同处一行，窄屏不溢出 $width', (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 852);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const MaterialApp(home: DownloadTasksPage()));
      await tester.pumpAndSettle();

      final category = find.byKey(const ValueKey('download-category-filter'));
      final status = find.byKey(const ValueKey('download-status-filter'));
      final statusLabel = find.descendant(
        of: status,
        matching: find.text('全部'),
      );
      expect(category.hitTestable(), findsOneWidget);
      expect(status.hitTestable(), findsOneWidget);
      expect(statusLabel, findsOneWidget);
      // 状态筛选合并为单个下拉控件，不再是一排独立的 ChoiceChip
      expect(find.byType(ChoiceChip), findsNothing);
      // 仅显示活跃开关已移入设置页，下载管理页不再出现
      expect(find.text('仅显示活跃'), findsNothing);
      expect(tester.takeException(), isNull);
      // 分类与状态控件同高、同中线，统一为 40 dp 胶囊
      expect(tester.getSize(category), tester.getSize(status));
      expect(tester.getSize(category).height, 40);
      expect(
        tester.getCenter(category).dy,
        closeTo(tester.getCenter(status).dy, 1),
      );
      expect(
        tester.getTopLeft(category).dx,
        lessThan(tester.getTopLeft(status).dx),
      );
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
}
