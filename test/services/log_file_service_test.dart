import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/logging/log_file_service.dart';

void main() {
  test('exported log text masks credentials', () {
    final redacted = LogFileService.redactLogText(
      '2026-01-01 请求 https://pt.example/download.php?id=1&passkey=SECRET123\n'
      'Cookie: uid=1; pass=abc\n'
      '普通日志行',
    );

    expect(redacted, isNot(contains('SECRET123')));
    expect(redacted, isNot(contains('uid=1')));
    expect(redacted, contains('普通日志行'));
    expect(redacted, contains('passkey=***'));
  });
}
