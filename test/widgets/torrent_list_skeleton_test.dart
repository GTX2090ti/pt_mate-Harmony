import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/widgets/torrent_list_skeleton.dart';

void main() {
  for (final width in [320.0, 360.0, 393.0, 769.0, 1280.0]) {
    testWidgets('${width.toInt()}dp 列表骨架屏保持列表样式且不溢出', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TorrentListSkeleton())),
      );
      await tester.pump(const Duration(milliseconds: 300));

      final skeleton = find.byType(TorrentListSkeleton);
      expect(skeleton, findsOneWidget);
      final listFinder = find.descendant(
        of: skeleton,
        matching: find.byType(ListView),
      );
      expect(listFinder, findsOneWidget);
      expect(
        find.descendant(of: skeleton, matching: find.byType(FadeTransition)),
        findsOneWidget,
      );

      final list = tester.widget<ListView>(listFinder);
      final delegate = list.childrenDelegate as SliverChildBuilderDelegate;
      expect(delegate.childCount, 8);
      expect(tester.takeException(), isNull);
    });
  }
}
