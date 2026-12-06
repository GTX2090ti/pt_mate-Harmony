import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/detail_page_route.dart';

/// 详情页转场的平台差异：非 iOS 用淡入（避免 Zoom 转场叠骨架的闪屏），
/// iOS 必须沿用 MaterialPageRoute 的 Cupertino 转场，否则左边缘侧滑返回失效。
void main() {
  Future<void> pumpHost(WidgetTester tester, TargetPlatform platform) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: platform),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.of(context).push(
                DetailPageRoute<void>(
                  builder: (_) => const Scaffold(body: Text('详情页内容')),
                ),
              ),
              child: const Text('打开详情'),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('Android/鸿蒙走淡入转场，不用默认缩放转场', (tester) async {
    await pumpHost(tester, TargetPlatform.android);
    final context = tester.element(find.text('打开详情'));
    final built = DetailPageRoute<void>(
      builder: (_) => const SizedBox(),
    ).buildTransitions(
      context,
      const AlwaysStoppedAnimation<double>(0.5),
      const AlwaysStoppedAnimation<double>(1),
      const SizedBox(),
    );

    expect(built, isA<ColoredBox>());
    // 底色常驻、只有内容参与淡入，避免不透明路由渐显时露出 Overlay 底色。
    expect((built as ColoredBox).child, isA<FadeTransition>());

    await tester.tap(find.text('打开详情'));
    await tester.pumpAndSettle();
    expect(find.text('详情页内容'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('iOS 保留 Cupertino 转场（侧滑返回依赖它）', (tester) async {
    await pumpHost(tester, TargetPlatform.iOS);
    final context = tester.element(find.text('打开详情'));
    final built = DetailPageRoute<void>(
      builder: (_) => const SizedBox(),
    ).buildTransitions(
      context,
      const AlwaysStoppedAnimation<double>(0.5),
      const AlwaysStoppedAnimation<double>(1),
      const SizedBox(),
    );

    expect(built, isNot(isA<ColoredBox>()));

    await tester.tap(find.text('打开详情'));
    await tester.pumpAndSettle();
    expect(find.text('详情页内容'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
