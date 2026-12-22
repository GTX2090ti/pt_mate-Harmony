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
import 'package:pt_mate/widgets/pigeon.dart';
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

Finder _trigger() => find.byKey(const ValueKey('tag-filter-trigger'));

Finder _option(TagType tag) => find.byKey(ValueKey('tag-filter-${tag.name}'));

Material _triggerMaterial(WidgetTester tester) {
  return tester.widget<Material>(
    find.descendant(of: _trigger(), matching: find.byType(Material)).first,
  );
}

Future<void> _openMenu(WidgetTester tester) async {
  await tester.tap(_trigger());
  await tester.pumpAndSettle();
}

ThemeData _pigeonTheme(WidgetTester tester) {
  final manager = ThemeManager(StorageService.instance);
  addTearDown(manager.dispose);
  return manager.lightTheme;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
  });

  tearDown(() {
    StorageService.instance.resetForTest();
  });

  testWidgets('收起态为排序式胶囊触发器，展开菜单保留各标签颜色', (tester) async {
    final theme = _pigeonTheme(tester);
    await _pumpBar(tester, width: 393, theme: theme);
    final scheme = theme.colorScheme;

    // 收起状态：只有「标签」触发器，不再平铺一排标签胶囊。
    expect(_trigger(), findsOneWidget);
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('tag-filter-hot')), findsNothing);
    expect(tester.getSize(_trigger()).height, 44);
    final inactiveMaterial = _triggerMaterial(tester);
    final shape = inactiveMaterial.shape! as StadiumBorder;
    expect(shape, isA<StadiumBorder>());
    expect(inactiveMaterial.color, scheme.surfaceContainerHighest);
    expect(shape.side.color, scheme.outlineVariant);
    expect(shape.side.width, 1);
    expect(tester.takeException(), isNull);

    await _openMenu(tester);
    expect(find.byKey(const ValueKey('tag-filter-menu-hint')), findsOneWidget);
    // 菜单可滚动但不显示 MenuAnchor 自带的白色滚动条。
    final menuContext = tester.element(_option(TagType.hot));
    final scrollbarTheme = ScrollbarTheme.of(menuContext);
    expect(
      scrollbarTheme.thumbColor?.resolve(const <WidgetState>{}),
      Colors.transparent,
    );
    expect(scrollbarTheme.thickness?.resolve(const <WidgetState>{}), 0);
    for (final tag in TagType.values) {
      expect(_option(tag), findsOneWidget, reason: '${tag.name} 应出现在菜单中');
    }
    // 菜单项保留每个标签自己的颜色标识。
    for (final tag in [
      TagType.hot,
      TagType.official,
      TagType.chinese,
      TagType.mandarin,
    ]) {
      final dot = tester.widget<Icon>(
        find.descendant(of: _option(tag), matching: find.byIcon(Icons.circle)),
      );
      expect(dot.color, tag.color, reason: '${tag.name} 颜色标识应保留');
    }
    // 未选中时没有勾选标记。
    expect(
      find.descendant(
        of: _option(TagType.hot),
        matching: find.byType(PigeonCheck),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('菜单内同时多选多个包含标签，选中态金色高亮并带勾选', (tester) async {
    final theme = _pigeonTheme(tester);
    final key = await _pumpBar(tester, width: 393, theme: theme);
    final scheme = theme.colorScheme;
    await _openMenu(tester);

    await tester.tap(_option(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.hot});
    // 点多选后菜单保持展开。
    expect(_option(TagType.official), findsOneWidget);
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (1)')),
      findsOneWidget,
    );
    final activeMaterial = _triggerMaterial(tester);
    expect(activeMaterial.color, PigeonPalette.gold);
    expect(
      (activeMaterial.shape! as StadiumBorder).side.color,
      PigeonPalette.ink.withValues(alpha: 0.28),
    );
    expect(
      tester
          .widget<Text>(
            find.descendant(of: _trigger(), matching: find.text('标签 (1)')),
          )
          .style
          ?.color,
      PigeonPalette.ink,
    );

    await tester.tap(_option(TagType.official));
    await tester.pumpAndSettle();
    await tester.tap(_option(TagType.chinese));
    await tester.pumpAndSettle();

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
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (3)')),
      findsOneWidget,
    );

    final selectedTint = Color.lerp(
      scheme.surfaceContainerLow,
      PigeonPalette.gold,
      0.23,
    );
    for (final tag in [TagType.hot, TagType.official, TagType.chinese]) {
      final item = _option(tag);
      expect(
        find.descendant(of: item, matching: find.byType(PigeonCheck)),
        findsOneWidget,
        reason: '${tag.name} 应显示金色勾选',
      );
      expect(
        tester.widget<MenuItemButton>(item).style?.backgroundColor?.resolve({}),
        selectedTint,
      );
      final dot = tester.widget<Icon>(
        find.descendant(of: item, matching: find.byIcon(Icons.circle)),
      );
      expect(dot.color, tag.color);
    }
    expect(
      find.descendant(
        of: _option(TagType.diy),
        matching: find.byType(PigeonCheck),
      ),
      findsNothing,
    );

    // 再次点击只取消当前标签，其他已选标签保留。
    await tester.tap(_option(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.official, TagType.chinese});
    expect(
      find.descendant(
        of: _option(TagType.hot),
        matching: find.byType(PigeonCheck),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: _option(TagType.official),
        matching: find.byType(PigeonCheck),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (2)')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('长按与右键菜单项切换排除状态并保留其他多选', (tester) async {
    final theme = _pigeonTheme(tester);
    final key = await _pumpBar(
      tester,
      width: 393,
      theme: theme,
      initialIncluded: const {TagType.hot, TagType.chinese},
    );
    await _openMenu(tester);
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (2)')),
      findsOneWidget,
    );

    await tester.longPress(_option(TagType.official));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.hot, TagType.chinese});
    expect(key.currentState!.excluded, {TagType.official});
    // 长按后菜单保持展开，方便继续多选。
    expect(_option(TagType.hot), findsOneWidget);
    expect(
      find.descendant(
        of: _option(TagType.official),
        matching: find.byIcon(Icons.cancel_outlined),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<MenuItemButton>(_option(TagType.official))
          .style
          ?.foregroundColor
          ?.resolve({}),
      theme.colorScheme.error,
    );
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (3)')),
      findsOneWidget,
    );

    // 已包含标签被长按时移入排除，其他包含标签不受影响。
    await tester.longPress(_option(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.chinese});
    expect(key.currentState!.excluded, {TagType.official, TagType.hot});

    // 右键再次切换排除，取消排除。
    await tester.tap(
      _option(TagType.official),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(key.currentState!.excluded, {TagType.hot});

    // 短按被排除的标签会移出排除而不加入包含。
    await tester.tap(_option(TagType.hot));
    await tester.pumpAndSettle();
    expect(key.currentState!.included, {TagType.chinese});
    expect(key.currentState!.excluded, isEmpty);
    expect(
      find.descendant(of: _trigger(), matching: find.text('标签 (1)')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 360.0, 393.0]) {
    testWidgets('窄屏 ${width.toInt()}dp 触发器与展开菜单均不溢出', (tester) async {
      final theme = _pigeonTheme(tester);
      await _pumpBar(
        tester,
        width: width,
        theme: theme,
        compact: true,
        initialIncluded: const {TagType.hot, TagType.chinese},
      );

      expect(tester.takeException(), isNull);
      expect(tester.getSize(_trigger()).height, 44);
      final triggerRect = tester.getRect(_trigger());
      expect(triggerRect.left, greaterThanOrEqualTo(0));
      expect(triggerRect.right, lessThanOrEqualTo(width));

      await _openMenu(tester);
      expect(tester.takeException(), isNull);
      final hotRect = tester.getRect(_option(TagType.hot));
      expect(hotRect.left, greaterThanOrEqualTo(0));
      expect(hotRect.right, lessThanOrEqualTo(width));

      // 20 个标签时菜单内部滚动，滚到底部最后一项仍完整可见。
      await tester.drag(_option(TagType.hot), const Offset(0, -1400));
      await tester.pumpAndSettle();
      final lastRect = tester.getRect(_option(TagType.blueRay));
      expect(lastRect.left, greaterThanOrEqualTo(0));
      expect(lastRect.right, lessThanOrEqualTo(width));
      expect(lastRect.top, greaterThanOrEqualTo(0));
      expect(lastRect.bottom, lessThanOrEqualTo(800));
      expect(tester.takeException(), isNull);
    });
  }
}
