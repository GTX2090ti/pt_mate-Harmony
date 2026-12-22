import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/app_tokens.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/widgets/tag_filter_bar.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _BarHarness extends StatefulWidget {
  const _BarHarness({
    super.key,
    required this.width,
    required this.compact,
    this.initialIncluded = const {},
    this.initialExcluded = const {},
  });

  final double width;
  final bool compact;
  final Set<TagType> initialIncluded;
  final Set<TagType> initialExcluded;

  @override
  State<_BarHarness> createState() => _BarHarnessState();
}

class _BarHarnessState extends State<_BarHarness> {
  late Set<TagType> included = Set<TagType>.of(widget.initialIncluded);
  late Set<TagType> excluded = Set<TagType>.of(widget.initialExcluded);
  final List<Set<TagType>> includedChanges = [];
  final List<Set<TagType>> excludedChanges = [];

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: SizedBox(
        width: widget.width,
        child: TagFilterBar(
          compact: widget.compact,
          includedTags: included,
          excludedTags: excluded,
          onIncludedChanged: (next) {
            includedChanges.add(Set<TagType>.of(next));
            setState(() => included = next);
          },
          onExcludedChanged: (next) {
            excludedChanges.add(Set<TagType>.of(next));
            setState(() => excluded = next);
          },
        ),
      ),
    );
  }
}

Future<GlobalKey<_BarHarnessState>> _pumpBar(
  WidgetTester tester, {
  required double width,
  ThemeData? theme,
  bool compact = false,
  Set<TagType> initialIncluded = const {},
  Set<TagType> initialExcluded = const {},
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final settings = DisplaySettingsManager(StorageService.instance);
  addTearDown(settings.dispose);
  final key = GlobalKey<_BarHarnessState>();
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<DisplaySettingsManager>.value(value: settings),
        Provider<StorageService>.value(value: StorageService.instance),
      ],
      child: MaterialApp(
        theme: theme,
        home: Scaffold(
          body: _BarHarness(
            key: key,
            width: width,
            compact: compact,
            initialIncluded: initialIncluded,
            initialExcluded: initialExcluded,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return key;
}

Finder _pill(TagType tag) => find.byKey(ValueKey('tag-filter-${tag.name}'));

Material _materialOf(WidgetTester tester, TagType tag) {
  return tester.widget<Material>(
    find.descendant(of: _pill(tag), matching: find.byType(Material)).first,
  );
}

StadiumBorder _shapeOf(WidgetTester tester, TagType tag) {
  return _materialOf(tester, tag).shape! as StadiumBorder;
}

Color? _foregroundOf(WidgetTester tester, TagType tag) {
  final button = tester.widget<OutlinedButton>(_pill(tag));
  return button.style?.foregroundColor?.resolve({});
}

ThemeData _pigeonTheme(WidgetTester tester, {bool dark = false}) {
  final manager = ThemeManager(StorageService.instance);
  addTearDown(manager.dispose);
  return dark ? manager.darkTheme : manager.lightTheme;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
  });

  tearDown(() {
    StorageService.instance.resetForTest();
  });

  testWidgets('标签渲染为与收藏一致的描边胶囊并保留各自颜色', (tester) async {
    final theme = _pigeonTheme(tester);
    await _pumpBar(tester, width: 393, theme: theme);
    final scheme = theme.colorScheme;

    for (final tag in TagType.values) {
      expect(_pill(tag), findsOneWidget, reason: '${tag.name} 胶囊应可见');
      final material = _materialOf(tester, tag);
      final shape = material.shape! as StadiumBorder;
      expect(shape, isA<StadiumBorder>(), reason: '${tag.name} 应为胶囊');
      // 未选中态与「收藏」按钮一致：纸面底色 + outlineVariant 描边。
      expect(material.color, scheme.surfaceContainerLow);
      expect(shape.side.color, scheme.outlineVariant);
      expect(shape.side.width, 1);
      final foreground = _foregroundOf(tester, tag)!;
      expect(foreground, isNot(PigeonPalette.gold));
      expect(foreground, isNot(scheme.onSurface));
    }

    // 每个标签保留自己的颜色倾向，而不是统一成同一种颜色。
    final hotFg = _foregroundOf(tester, TagType.hot)!;
    final officialFg = _foregroundOf(tester, TagType.official)!;
    final chineseFg = _foregroundOf(tester, TagType.chinese)!;
    expect(hotFg, isNot(officialFg));
    expect(hotFg.r, greaterThan(hotFg.b), reason: 'HOT 保留暖橙色');
    expect(officialFg.b, greaterThan(officialFg.r), reason: '官方保留蓝色');
    expect(chineseFg.g, greaterThan(chineseFg.r), reason: '中字保留绿色');
    expect(chineseFg.g, greaterThan(chineseFg.b), reason: '中字保留绿色');
    expect(tester.takeException(), isNull);
  });

  testWidgets('短按可同时多选多个包含标签并分别显示勾选', (tester) async {
    final theme = _pigeonTheme(tester);
    final key = await _pumpBar(tester, width: 393, theme: theme);
    final scheme = theme.colorScheme;

    await tester.tap(_pill(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.hot});
    expect(key.currentState!.excluded, isEmpty);
    expect(
      find.descendant(
        of: _pill(TagType.hot),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(
      _shapeOf(tester, TagType.hot).side.color,
      isNot(scheme.outlineVariant),
    );
    final selectedColor = _materialOf(tester, TagType.hot).color!;
    expect(selectedColor, isNot(PigeonPalette.gold));
    expect(selectedColor, isNot(scheme.surfaceContainerLow));
    expect(selectedColor.r, greaterThan(selectedColor.b));

    await tester.tap(_pill(TagType.official));
    await tester.pumpAndSettle();
    await tester.tap(_pill(TagType.chinese));
    await tester.pumpAndSettle();

    // 多选：三个标签同时保持包含状态。
    expect(key.currentState!.included, {
      TagType.hot,
      TagType.official,
      TagType.chinese,
    });
    expect(key.currentState!.includedChanges, [
      {TagType.hot},
      {TagType.hot, TagType.official},
      {TagType.hot, TagType.official, TagType.chinese},
    ]);
    for (final tag in [TagType.hot, TagType.official, TagType.chinese]) {
      expect(
        find.descendant(
          of: _pill(tag),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
        reason: '${tag.name} 应显示勾选',
      );
    }
    // 未选中的标签保持纸面底色且没有勾选。
    expect(_materialOf(tester, TagType.diy).color, scheme.surfaceContainerLow);
    expect(
      find.descendant(
        of: _pill(TagType.diy),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsNothing,
    );

    // 再次点击只取消当前标签，其他已选标签保留。
    await tester.tap(_pill(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.official, TagType.chinese});
    expect(
      find.descendant(
        of: _pill(TagType.hot),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: _pill(TagType.official),
        matching: find.byIcon(Icons.check_rounded),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('长按与右键切换排除状态同时保留其他多选', (tester) async {
    final theme = _pigeonTheme(tester);
    final key = await _pumpBar(
      tester,
      width: 393,
      theme: theme,
      initialIncluded: const {TagType.hot, TagType.chinese},
    );

    await tester.longPress(_pill(TagType.official));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.hot, TagType.chinese});
    expect(key.currentState!.excluded, {TagType.official});
    expect(
      find.descendant(
        of: _pill(TagType.official),
        matching: find.byIcon(Icons.cancel_outlined),
      ),
      findsOneWidget,
    );

    // 已包含标签被长按时移入排除，其他包含标签不受影响。
    await tester.longPress(_pill(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.chinese});
    expect(key.currentState!.excluded, {TagType.official, TagType.hot});

    // 右键再次切换排除，取消排除。
    await tester.tap(
      _pill(TagType.official),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.excluded, {TagType.hot});

    // 短按被排除的标签会移出排除而不加入包含。
    await tester.tap(_pill(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.chinese});
    expect(key.currentState!.excluded, isEmpty);
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 393.0]) {
    testWidgets('窄屏 ${width.toInt()}dp 横向滚动、不挤压不溢出', (tester) async {
      final theme = _pigeonTheme(tester);
      await _pumpBar(tester, width: width, theme: theme, compact: true);

      expect(tester.takeException(), isNull);
      final scroll = find.byType(SingleChildScrollView);
      expect(scroll, findsOneWidget);
      expect(
        tester.widget<SingleChildScrollView>(scroll).scrollDirection,
        Axis.horizontal,
      );

      // 所有胶囊保持同样的高度且不被压扁。
      final heights = <double>{};
      for (final tag in TagType.values) {
        final size = tester.getSize(_pill(tag));
        heights.add(size.height);
        expect(
          size.width,
          greaterThanOrEqualTo(56),
          reason: '${tag.name} 不被压缩',
        );
      }
      expect(heights, hasLength(1));
      expect(heights.single, greaterThanOrEqualTo(44));

      // 横向滚动后最后一个标签完整落在视口内。
      await tester.drag(scroll, const Offset(-4000, 0));
      await tester.pumpAndSettle();
      final last = _pill(TagType.blueRay);
      expect(last, findsOneWidget);
      expect(tester.getTopLeft(last).dx, greaterThanOrEqualTo(0));
      expect(tester.getTopRight(last).dx, lessThanOrEqualTo(width + 0.01));
      expect(tester.takeException(), isNull);
    });
  }
}
