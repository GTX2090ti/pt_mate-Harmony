import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/torrent_detail_skeleton.dart';

void main() {
  Future<void> pumpSkeleton(
    WidgetTester tester,
    Size size, {
    Brightness brightness = Brightness.light,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true, brightness: brightness),
        home: const Scaffold(
          body: TorrentDetailSkeleton(key: ValueKey('detail-skeleton')),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
  }

  group('TorrentDetailSkeleton 全屏骨架屏', () {
    for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
      testWidgets('${width.toInt()}dp 铺满整屏且不溢出', (tester) async {
        const height = 800.0;
        await pumpSkeleton(tester, Size(width, height));

        final skeleton = find.byKey(const ValueKey('detail-skeleton'));
        expect(skeleton, findsOneWidget);
        final rect = tester.getRect(skeleton);
        expect(rect.left, 0);
        expect(rect.top, 0);
        expect(rect.width, closeTo(width, 0.5));
        expect(rect.height, closeTo(height, 0.5));

        final cards = find.descendant(
          of: skeleton,
          matching: find.byType(Card),
        );
        expect(cards, findsNWidgets(2));

        final verticalPadding = width > 768 ? 16.0 : 8.0;
        // 第一张卡从内容区顶部开始，内容卡一直撑到页面底部附近：
        // 不再只有顶部两张小卡片、下面大片空背景。
        expect(
          tester.getTopLeft(cards.at(0)).dy,
          closeTo(verticalPadding, 0.5),
        );
        final contentRect = tester.getRect(cards.at(1));
        expect(contentRect.bottom, closeTo(height - verticalPadding, 0.5));
        if (width > 768) {
          expect(tester.getSize(cards.at(0)).width, closeTo(212, 0.5));
        }

        // 微光动画运行中。
        expect(
          find.descendant(of: skeleton, matching: find.byType(ShaderMask)),
          findsOneWidget,
        );
        expect(tester.hasRunningAnimations, isTrue);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('暗色主题同样铺满且不溢出', (tester) async {
      await pumpSkeleton(
        tester,
        const Size(360, 800),
        brightness: Brightness.dark,
      );
      expect(find.byKey(const ValueKey('detail-skeleton')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('减少动态效果时退化为静态骨架', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: const Scaffold(
            body: TorrentDetailSkeleton(key: ValueKey('detail-skeleton')),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(ShaderMask), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      expect(tester.takeException(), isNull);
    });
  });
}
