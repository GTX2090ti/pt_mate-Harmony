import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/aggregate_search_service.dart';

void main() {
  group('AggregateSearchService.resolveConcurrency', () {
    test('正常线程数原样使用', () {
      expect(AggregateSearchService.resolveConcurrency(3), 3);
      expect(AggregateSearchService.resolveConcurrency(1), 1);
      expect(AggregateSearchService.resolveConcurrency(10), 10);
    });

    test('0 或负数回退为 1，避免搜索永远不完成', () {
      // searchThreads 来自持久化设置/备份恢复，未做范围校验；
      // 为 0 时并发窗口一次都进不去，completer 永不完成。
      expect(AggregateSearchService.resolveConcurrency(0), 1);
      expect(AggregateSearchService.resolveConcurrency(-5), 1);
    });
  });
}
