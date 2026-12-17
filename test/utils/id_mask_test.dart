import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/format.dart';

void main() {
  group('Formatters.maskId', () {
    test('空字符串保持不变', () {
      expect(Formatters.maskId(''), '');
    });

    test('短 ID 完全打码，不泄露长度', () {
      expect(Formatters.maskId('a'), '***');
      expect(Formatters.maskId('ab'), '***');
    });

    test('中等长度保留首字符', () {
      expect(Formatters.maskId('abcd'), 'a****');
    });

    test('较长 ID 保留前两个字符', () {
      expect(Formatters.maskId('username123'), 'us****');
    });
  });
}
