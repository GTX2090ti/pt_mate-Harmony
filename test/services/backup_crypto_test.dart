import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/utils/backup_crypto.dart';

void main() {
  const password = 'alpha-passphrase';
  const plaintext = '{"version":"1.4.0","data":{"password":"hunter2"}}';

  test('encrypts and decrypts a backup envelope', () {
    final envelope = BackupCipher.encrypt(
      plaintext,
      password,
      iterations: 1000,
    );
    expect(BackupCipher.isEnvelope(envelope), isTrue);
    expect(envelope, isNot(contains('hunter2')));
    expect(envelope, isNot(contains('"version"')));
    expect(BackupCipher.decryptEnvelope(envelope, password), plaintext);
  });

  test('produces distinct ciphertexts for the same plaintext', () {
    final a = BackupCipher.encrypt(plaintext, password, iterations: 1000);
    final b = BackupCipher.encrypt(plaintext, password, iterations: 1000);
    expect(a, isNot(b));
    expect(BackupCipher.decryptEnvelope(a, password), plaintext);
    expect(BackupCipher.decryptEnvelope(b, password), plaintext);
  });

  test('rejects wrong password and tampered ciphertext', () {
    final envelope = BackupCipher.encrypt(
      plaintext,
      password,
      iterations: 1000,
    );
    expect(
      () => BackupCipher.decryptEnvelope(envelope, 'wrong-password'),
      throwsA(isA<BackupCryptoException>()),
    );

    final json = jsonDecode(envelope) as Map<String, dynamic>;
    final data = base64Decode(json['data'] as String);
    data[data.length - 1] ^= 0xff;
    json['data'] = base64Encode(data);
    expect(
      () => BackupCipher.decryptEnvelope(jsonEncode(json), password),
      throwsA(isA<BackupCryptoException>()),
    );
  });

  test('does not treat legacy plaintext backups as envelopes', () {
    final legacy = jsonEncode({
      'version': '1.4.0',
      'timestamp': '2026-01-01T00:00:00.000',
      'data': {'name': 'legacy'},
    });
    expect(BackupCipher.isEnvelope(legacy), isFalse);
    expect(BackupCipher.isEnvelope('not json'), isFalse);
  });

  test('rejects empty password and invalid envelope fields', () {
    expect(
      () => BackupCipher.encrypt(plaintext, ''),
      throwsA(isA<BackupCryptoException>()),
    );
    expect(
      () => BackupCipher.decryptEnvelope(
        jsonEncode({'format': BackupCipher.magic, 'formatVersion': 1}),
        password,
      ),
      throwsA(isA<BackupCryptoException>()),
    );
  });

  test('derives deterministic keys with PBKDF2', () {
    final salt = List<int>.generate(16, (i) => i);
    final k1 = BackupCipher.deriveKey('pw', salt, 10);
    final k2 = BackupCipher.deriveKey('pw', salt, 10);
    expect(k1, k2);
    expect(k1.length, 32);
    expect(BackupCipher.deriveKey('pw2', salt, 10), isNot(k1));
  });
}
