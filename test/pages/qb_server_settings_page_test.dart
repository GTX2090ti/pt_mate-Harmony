import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/pages/qb_server_settings_page.dart';

void main() {
  Future<void> openDialog(
    WidgetTester tester, {
    String initialName = 'movies',
    String initialPath = '/data/movies',
    Set<String> existingNames = const {'movies', 'tv'},
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () => showDialog<CategoryEditResult>(
                context: context,
                builder: (_) => CategoryEditDialog(
                  initialName: initialName,
                  initialPath: initialPath,
                  existingNames: existingNames,
                ),
              ),
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
  }

  testWidgets('分类编辑对话框同时修改名称与保存路径', (tester) async {
    CategoryEditResult? captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: ElevatedButton(
              onPressed: () async {
                captured = await showDialog<CategoryEditResult>(
                  context: context,
                  builder: (_) => const CategoryEditDialog(
                    initialName: 'movies',
                    initialPath: '/data/movies',
                    existingNames: {'movies', 'tv'},
                  ),
                );
              },
              child: const Text('打开'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();

    expect(find.text('编辑分类'), findsOneWidget);
    expect(find.text('分类名称'), findsOneWidget);
    expect(find.text('保存路径'), findsOneWidget);
    expect(find.text('movies'), findsOneWidget);
    expect(find.text('/data/movies'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('category-edit-name')),
      '  films  ',
    );
    await tester.enterText(
      find.byKey(const ValueKey('category-edit-path')),
      ' /data/films ',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();

    expect(captured?.name, 'films');
    expect(captured?.savePath, '/data/films');
  });

  testWidgets('分类编辑对话框拦截空名称与重名，允许保留原名称', (tester) async {
    // 空名称
    await openDialog(tester);
    await tester.enterText(
      find.byKey(const ValueKey('category-edit-name')),
      '   ',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('分类名称不能为空'), findsOneWidget);

    // 与已有分类重名
    await tester.enterText(
      find.byKey(const ValueKey('category-edit-name')),
      'tv',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('已存在同名分类'), findsOneWidget);
    expect(find.text('编辑分类'), findsOneWidget);

    // 改回原名只改路径是允许的
    await tester.enterText(
      find.byKey(const ValueKey('category-edit-name')),
      'movies',
    );
    await tester.enterText(
      find.byKey(const ValueKey('category-edit-path')),
      '',
    );
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(find.text('编辑分类'), findsNothing);
  });
}
