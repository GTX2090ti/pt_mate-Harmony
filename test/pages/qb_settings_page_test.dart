import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/pages/qb_settings_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('下载器设置页不再展示外观板块', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MaterialApp(home: QbSettingsPage()));
    await tester.pumpAndSettle();

    expect(find.text('外观'), findsNothing);
    expect(find.text('主题'), findsNothing);
    expect(find.text('跟随系统深色模式'), findsNothing);
    expect(find.text('晴空'), findsNothing);
    expect(find.text('蓝天'), findsNothing);
    expect(find.text('月夜'), findsNothing);

    expect(find.text('任务工具'), findsOneWidget);
    expect(find.text('高级'), findsOneWidget);
    expect(find.text('自动刷新间隔'), findsOneWidget);
    expect(find.text('显示全部任务'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
