import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_config.dart';
import 'package:pt_mate/services/downloader/single_download_flow.dart';

void main() {
  for (final mode in ['cancel', 'local', 'remote']) {
    test('PigGo single download: $mode', () async {
      final calls = <String>[];
      final confirmed = await confirmSingleDownload(
        deferUrl: true,
        resolveUrl: () async {
          calls.add('sign');
          return 'https://piggo.me/example';
        },
        confirm: (previewUrl) async {
          expect(previewUrl, isNull);
          calls.add('dialog');
          return switch (mode) {
            'local' => {
              'downloadToLocal': true,
              'clientConfig': null,
              'password': null,
            },
            'remote' => {'downloadToLocal': false, 'category': 'some category'},
            _ => null,
          };
        },
      );
      await dispatchSingleDownload(
        confirmed: confirmed,
        saveLocal: (url) async {
          expect(url, 'https://piggo.me/example');
          calls.add('local');
        },
        enqueueRemote: (url, options) async {
          expect(url, 'https://piggo.me/example');
          expect(options['category'], 'some category');
          calls.add('remote');
        },
      );
      expect(calls, mode == 'cancel' ? ['dialog'] : ['dialog', 'sign', mode]);
    });
  }

  test(
    'other sites retain pre-dialog URL resolution and reuse the URL',
    () async {
      final calls = <String>[];
      final confirmed = await confirmSingleDownload(
        deferUrl: false,
        resolveUrl: () async {
          calls.add('resolve');
          return 'https://example.test/torrent';
        },
        confirm: (previewUrl) async {
          expect(previewUrl, 'https://example.test/torrent');
          calls.add('dialog');
          return {'downloadToLocal': true};
        },
      );
      expect(confirmed?.url, 'https://example.test/torrent');
      expect(calls, ['resolve', 'dialog']);
    },
  );

  test('本地模式遗留的 null 凭据给出可读错误，而不是类型转换异常', () {
    expect(
      () => requireRemoteDownloadTarget({
        'downloadToLocal': true,
        'clientConfig': null,
        'password': null,
      }),
      throwsA(
        predicate(
          (e) =>
              e.toString().contains('未选择下载器') &&
              !e.toString().contains('is not a subtype'),
        ),
      ),
    );
  });

  test('远程模式返回下载器配置与密码', () {
    const config = QbittorrentConfig(
      id: 'qb',
      name: 'qb',
      host: 'http://localhost',
      port: 8080,
      username: 'admin',
      password: '',
    );

    final target = requireRemoteDownloadTarget({
      'downloadToLocal': false,
      'clientConfig': config,
      'password': 'secret',
    });

    expect(target.clientConfig, same(config));
    expect(target.password, 'secret');
  });
}
