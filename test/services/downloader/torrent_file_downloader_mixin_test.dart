import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/downloader/torrent_file_downloader_mixin.dart';

class _DownloadHarness with TorrentFileDownloaderMixin {}

class _RecordingHttpClientAdapter implements HttpClientAdapter {
  Map<String, dynamic>? lastHeaders;
  Uri? lastUri;
  int requestCount = 0;
  int timeoutCount = 0;

  /// 默认回一段最小 bencode（`d3:4`），首字节 'd' 才算合法种子
  List<int> body = const <int>[100, 51, 58, 52];

  /// 非空时由适配器直接抛出，用于模拟 Dio 的底层失败（message 为 null）
  Object? throwError;

  /// 默认 200；设为 >=400 可模拟站点拒绝下载。
  int statusCode = 200;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    lastHeaders = Map<String, dynamic>.from(options.headers);
    lastUri = options.uri;
    if (throwError != null) {
      throw throwError!;
    }
    if (requestCount <= timeoutCount) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
    }
    return ResponseBody.fromBytes(body, statusCode);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  group('TorrentFileDownloaderMixin', () {
    test(
      'attaches a generic Web site cookie to same-origin downloads',
      () async {
        final adapter = _RecordingHttpClientAdapter();
        final dio = Dio()..httpClientAdapter = adapter;
        final harness = _DownloadHarness();

        final result = await harness.downloadTorrentFileCommon(
          dio,
          '##https://jpopsuki.eu/torrents.php?action=download&id=1',
          siteConfig: const SiteConfig(
            id: 'jpopsuki',
            name: 'JPopSuki',
            baseUrl: 'https://jpopsuki.eu/',
            cookie: 'PHPSESSID=fixture',
            siteType: SiteType.web,
          ),
        );

        expect(result, const <int>[100, 51, 58, 52]);
        expect(adapter.lastHeaders?['Cookie'], 'PHPSESSID=fixture');
      },
    );

    test('never sends a site cookie to a third-party download host', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      final harness = _DownloadHarness();

      await harness.downloadTorrentFileCommon(
        dio,
        'https://cdn.example.net/file.torrent',
        siteConfig: const SiteConfig(
          id: 'web-site',
          name: 'Web Site',
          baseUrl: 'https://tracker.example.org/',
          cookie: 'sid=fixture',
          siteType: SiteType.web,
        ),
      );

      expect(adapter.lastHeaders?.containsKey('Cookie'), isFalse);
    });

    test('retries the torrent request once after a timeout', () async {
      final adapter = _RecordingHttpClientAdapter()..timeoutCount = 1;
      final dio = Dio()..httpClientAdapter = adapter;
      final harness = _DownloadHarness();

      final result = await harness.downloadTorrentFileCommon(
        dio,
        'https://tracker.example.org/download/1',
      );

      expect(result, const <int>[100, 51, 58, 52]);
      expect(adapter.requestCount, 2);
    });

    test('站点回 200 但内容是网页时，不把字节丢给下载器', () async {
      final adapter = _RecordingHttpClientAdapter()
        ..body = '<html><body>please login</body></html>'.codeUnits;
      final dio = Dio()..httpClientAdapter = adapter;
      final harness = _DownloadHarness();

      await expectLater(
        harness.downloadTorrentFileCommon(
          dio,
          'https://tracker.example.org/download.php?id=9',
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('站点返回的不是种子文件') &&
                e.toString().contains('0x3c') &&
                e.toString().contains('please login'),
          ),
        ),
      );
    });

    test('站点回空内容时单独报错，不和网页内容混成一条', () async {
      final adapter = _RecordingHttpClientAdapter()..body = const <int>[];
      final dio = Dio()..httpClientAdapter = adapter;
      final harness = _DownloadHarness();

      await expectLater(
        harness.downloadTorrentFileCommon(
          dio,
          'https://tracker.example.org/download.php?id=9',
        ),
        throwsA(predicate((e) => e.toString().contains('空内容'))),
      );
    });

    test('空下载地址直接报错，不发 HTTP 请求', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(dio, '   '),
        throwsA(predicate((e) => e.toString().contains('下载地址为空'))),
      );
      expect(adapter.requestCount, 0);
    });

    test('磁力链接不会被当作种子直链去中转下载', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          'magnet:?xt=urn:btih:abcdef0123456789',
        ),
        throwsA(predicate((e) => e.toString().contains('不是 http(s) 直链'))),
      );
      expect(adapter.requestCount, 0);
    });

    test('相对下载地址按站点 baseUrl 补全后再中转', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      final result = await _DownloadHarness().downloadTorrentFileCommon(
        dio,
        ' ##download.php?id=68&amp;passkey=abc ',
        siteConfig: const SiteConfig(
          id: 'nexus',
          name: 'Nexus',
          baseUrl: 'https://pt.example.com/',
          siteType: SiteType.nexusphpweb,
        ),
      );

      expect(result, const <int>[100, 51, 58, 52]);
      expect(
        adapter.lastUri.toString(),
        'https://pt.example.com/download.php?id=68&passkey=abc',
      );
      expect(adapter.lastUri!.queryParameters['passkey'], 'abc');
    });

    test('大写/带 ## 的磁力链接同样不进入中转，报错带原始地址', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          ' ##MAGNET:?xt=urn:btih:abcdef&amp;dn=movie ',
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('不是 http(s) 直链') &&
                e.toString().toLowerCase().contains('magnet') &&
                e.toString().contains('原始地址'),
          ),
        ),
      );
      expect(adapter.requestCount, 0);
    });

    test('真无法解析的地址报错时附带原始地址', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          '/download.php?id=68',
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('无法解析') &&
                e.toString().contains('原始地址：/download.php?id=68'),
          ),
        ),
      );
      expect(adapter.requestCount, 0);
    });

    test('整行网页文本不会被拼成 URL 去请求', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          'Some Movie 2024 1080p\n12.3 GB',
          siteConfig: const SiteConfig(
            id: 'nexus',
            name: 'Nexus',
            baseUrl: 'https://pt.example.com/',
            siteType: SiteType.nexusphpweb,
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('无法解析') &&
                e.toString().contains('原始地址'),
          ),
        ),
      );
      expect(adapter.requestCount, 0);
    });

    test('站点地址带 index.php 时请求站点目录下的 download.php', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await _DownloadHarness().downloadTorrentFileCommon(
        dio,
        'download.php?id=68&passkey=abc',
        siteConfig: const SiteConfig(
          id: 'kamept',
          name: 'KamePT',
          baseUrl: 'https://kamept.com/index.php',
          cookie: 'session=test-cookie',
          siteType: SiteType.nexusphpweb,
        ),
      );

      expect(
        adapter.lastUri.toString(),
        'https://kamept.com/download.php?id=68&passkey=abc',
      );
    });

    test('下载地址 host 带 www 时仍附带站点 Cookie 和 Referer', () async {
      final adapter = _RecordingHttpClientAdapter();
      final dio = Dio()..httpClientAdapter = adapter;

      await _DownloadHarness().downloadTorrentFileCommon(
        dio,
        'https://www.pt.example.com/download.php?id=68',
        siteConfig: const SiteConfig(
          id: 'nexus',
          name: 'Nexus',
          baseUrl: 'https://pt.example.com/',
          cookie: 'session=test-cookie',
          siteType: SiteType.nexusphpweb,
        ),
      );

      expect(adapter.lastHeaders?['Cookie'], 'session=test-cookie');
      expect(adapter.lastHeaders?['Referer'], 'https://pt.example.com/');
    });

    test('中转 404 的错误带打码 URL、Cookie/Referer 状态与重定向数', () async {
      final adapter = _RecordingHttpClientAdapter()..statusCode = 404;
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          'https://pt.example.com/download.php?id=68&passkey=SECRET',
          siteConfig: const SiteConfig(
            id: 'nexus',
            name: 'Nexus',
            baseUrl: 'https://pt.example.com/',
            cookie: 'session=test-cookie',
            siteType: SiteType.nexusphpweb,
          ),
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('HTTP 404') &&
                e.toString().contains('passkey=***') &&
                !e.toString().contains('SECRET') &&
                e.toString().contains('cookie=yes') &&
                e.toString().contains('referer=yes') &&
                e.toString().contains('redirects=0'),
          ),
        ),
      );
      expect(adapter.requestCount, 1);
    });

    test('底层网络错误不再被吞成 null，会带出类型和原因', () async {
      final adapter = _RecordingHttpClientAdapter()
        ..throwError = const SocketException('Network is unreachable');
      final dio = Dio()..httpClientAdapter = adapter;

      await expectLater(
        _DownloadHarness().downloadTorrentFileCommon(
          dio,
          'https://tracker.example.org/download.php?id=9',
        ),
        throwsA(
          predicate(
            (e) =>
                e.toString().contains('Network is unreachable') &&
                !e.toString().endsWith(': null'),
          ),
        ),
      );
    });
  });
}
