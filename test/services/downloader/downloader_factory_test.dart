import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_config.dart';
import 'package:pt_mate/services/downloader/downloader_factory.dart';

void main() {
  tearDown(DownloaderFactory.clearCache);

  test('password cache stores a hash instead of plaintext', () {
    const config = QbittorrentConfig(
      id: 'factory-hash-test',
      name: 'test',
      host: '127.0.0.1',
      port: 8080,
      username: 'admin',
      password: 'alpha-passphrase',
    );

    final client = DownloaderFactory.getClient(
      config: config,
      password: 'beta-passphrase',
    );
    final fingerprint = DownloaderFactory.cachedPasswordFingerprintForTest(
      config.id,
    );

    expect(fingerprint, isNotNull);
    expect(fingerprint, isNot('beta-passphrase'));
    expect(fingerprint, isNot(contains('beta')));
    expect(fingerprint!.length, 64);

    expect(
      DownloaderFactory.getClient(
        config: config,
        password: 'beta-passphrase',
      ),
      same(client),
    );
    expect(
      DownloaderFactory.getClient(
        config: config,
        password: 'gamma-passphrase',
      ),
      isNot(same(client)),
    );

    DownloaderFactory.clearConfigCache(config.id);
    expect(DownloaderFactory.cachedPasswordFingerprintForTest(config.id), isNull);
  });
}
