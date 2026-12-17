import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/format.dart';

void main() {
  group('FormatUtil.parseSizeToBytes', () {
    test('parses human-readable size strings without losing precision', () {
      expect(FormatUtil.parseSizeToBytes('1.5 GB'), 1610612736);
      expect(FormatUtil.parseSizeToBytes('2 GB'), 2147483648);
      expect(FormatUtil.parseSizeToBytes('1,024 MB'), 1073741824);
      expect(FormatUtil.parseSizeToBytes('512 B'), 512);
    });

    test('keeps numeric byte values as-is', () {
      expect(FormatUtil.parseSizeToBytes(4096), 4096);
      expect(FormatUtil.parseSizeToBytes('4096'), 4096);
    });

    test('returns null for unparseable values', () {
      expect(FormatUtil.parseSizeToBytes('unknown'), isNull);
      expect(FormatUtil.parseSizeToBytes(null), isNull);
    });
  });
}
