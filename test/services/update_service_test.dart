import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/update_service.dart';

void main() {
  group('UpdateCheckResult', () {
    test('accepts allowlisted HTTPS download URLs only', () {
      expect(
        UpdateCheckResult.sanitizeDownloadUrl(
          'https://github.com/owner/repo/releases/download/v1/app.hap',
        ),
        isNotNull,
      );
      expect(
        UpdateCheckResult.sanitizeDownloadUrl(
          'https://objects.githubusercontent.com/asset.hap',
        ),
        isNotNull,
      );
      for (final bad in [
        'http://github.com/owner/repo/releases/app.hap',
        'https://evil.example.com/app.hap',
        'https://github.com.evil.example/app.hap',
        'https://user:secretpw@github.com/app.hap',
        'javascript:alert(1)',
        '',
        null,
      ]) {
        expect(
          UpdateCheckResult.sanitizeDownloadUrl(bad),
          isNull,
          reason: '$bad 不应被接受',
        );
      }
    });

    test('drops untrusted URLs when parsing check result', () {
      final result = UpdateCheckResult.fromJson({
        'has_update': true,
        'latest_version': '2.30.0',
        'download_url': 'https://evil.example.com/app.hap',
      });
      expect(result.downloadUrl, isNull);
      expect(result.hasUpdate, isTrue);
    });

    test('parses and verifies optional sha256', () {
      final payload = utf8.encode('update-binary');
      final digest = sha256.convert(payload).toString();
      final result = UpdateCheckResult.fromJson({
        'has_update': true,
        'latest_version': '2.30.0',
        'download_url': 'https://github.com/owner/repo/releases/app.hap',
        'sha256': digest.toUpperCase(),
      });

      expect(result.sha256, digest);
      expect(result.verifySha256(payload), isTrue);
      expect(result.verifySha256(utf8.encode('tampered')), isFalse);
      expect(
        UpdateCheckResult.fromJson({
          'has_update': true,
          'sha256': 'not-a-sha256',
        }).sha256,
        isNull,
      );
      expect(
        UpdateCheckResult(hasUpdate: true).verifySha256(payload),
        isTrue,
        reason: '未提供 sha256 时不阻断',
      );
    });
  });

  group('UpdateService.normalizeServerUrl', () {
    test('normalizes valid URLs and rejects invalid ones', () {
      expect(
        UpdateService.normalizeServerUrl(' https://update.example.org/ '),
        'https://update.example.org',
      );
      expect(
        UpdateService.normalizeServerUrl('https://update.example.org/api/'),
        'https://update.example.org/api',
      );
      expect(UpdateService.normalizeServerUrl(''), isNull);
      expect(UpdateService.normalizeServerUrl('ftp://example.org'), isNull);
      expect(
        UpdateService.normalizeServerUrl('https://user:pw@example.org'),
        isNull,
      );
    });
  });
}
