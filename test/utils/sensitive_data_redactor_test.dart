import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/sensitive_data_redactor.dart';

void main() {
  group('SensitiveDataRedactor', () {
    test('masks secrets in URLs', () {
      final text = SensitiveDataRedactor.redact(
        'GET https://pt.example/download.php?id=1&passkey=SECRET123 '
        'and https://pt.example/dl/42/ABCDEF123456',
      );

      expect(text, isNot(contains('SECRET123')));
      expect(text, isNot(contains('ABCDEF123456')));
      expect(text, contains('passkey=***'));
      expect(text, contains('/dl/42/***'));
    });

    test('masks JSON fields and inline parameters', () {
      final text = SensitiveDataRedactor.redact(
        '{"password":"hunter2","passKey":"secretPassValue","cookie":"uid=1; pass=x",'
        ' "api_key": "key123"} token=abc123',
      );

      expect(text, isNot(contains('hunter2')));
      expect(text, isNot(contains('secretPassValue')));
      expect(text, isNot(contains('uid=1')));
      expect(text, isNot(contains('key123')));
      expect(text, isNot(contains('abc123')));
    });

    test('masks cookie and authorization headers', () {
      final text = SensitiveDataRedactor.redact(
        'Cookie: uid=1; pass=abc; cf=xyz\n'
        'Authorization: Bearer tokValue',
      );

      expect(text, isNot(contains('uid=1')));
      expect(text, isNot(contains('tokValue')));
      expect(text, contains('Cookie: ***'));
      expect(text, contains('Authorization: ***'));
    });

    test('truncates long responses while keeping a useful prefix', () {
      final text = SensitiveDataRedactor.redact(
        'Error: ${'x' * 1000}',
        maxLength: 50,
      );

      expect(text.length, lessThanOrEqualTo(51));
      expect(text, startsWith('Error: '));
      expect(text, endsWith('…'));
    });

    test('keeps harmless text unchanged', () {
      expect(SensitiveDataRedactor.redact('连接超时，请检查网络'), '连接超时，请检查网络');
    });

    test('masks labeled passkey text from HTML and logs', () {
      final text = SensitiveDataRedactor.redact(
        'Passkey: alphaNumeric12 密钥：betaNumeric34 密匙: gammaNumeric56',
      );
      expect(text, isNot(contains('alphaNumeric12')));
      expect(text, isNot(contains('betaNumeric34')));
      expect(text, isNot(contains('gammaNumeric56')));
      expect(text, contains('Passkey: ***'));
    });
  });
}
