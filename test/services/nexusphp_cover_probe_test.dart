import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';
import 'package:pt_mate/services/api/web_adapter.dart';

/// 详情页封面解析：简介里的失效外链（旧 Google 相册等）不能一张张等满超时，
/// 否则单条封面解析会长时间占住全局 2 个并发槽，列表封面「很久不出来」。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const detailHtml = '''
<html><body>
<div id="kdescr">
  <img src="https://img1.example.com/a.jpg">
  <img src="https://img2.example.com/b.jpg">
  <img src="https://img3.example.com/c.jpg">
  <img src="https://img4.example.com/d.jpg">
  <img src="https://img5.example.com/e.jpg">
  <img src="https://img6.example.com/f.jpg">
</div>
</body></html>
''';

  SiteConfig siteConfig({String? cookie}) => SiteConfig(
    id: 'cover-probe-test',
    name: 'cover-probe-test',
    baseUrl: 'https://example.com/',
    siteType: SiteType.nexusphpweb,
    templateId: 'cover-probe-test',
    cookie: cookie,
  );

  SiteConfigTemplate template() => const SiteConfigTemplate(
    id: 'cover-probe-test',
    name: 'cover-probe-test',
    baseUrls: ['https://example.com/'],
    siteType: SiteType.nexusphpweb,
    infoFinder: {
      'detail': {
        'rows': {'selector': 'div#kdescr'},
      },
    },
  );

  Future<NexusPHPWebAdapter> adapterWith(
    _MockHttpAdapter mock, {
    SiteConfig? config,
  }) async {
    final site = config ?? siteConfig();
    final adapter = NexusPHPWebAdapter();
    await adapter.init(site);
    adapter.setCustomTemplate(template());
    final dio = WebAdapterCore.createCookieDio(site)
      ..httpClientAdapter = mock;
    adapter.debugUseDio(dio);
    return adapter;
  }

  test('简介里全是失效图：最多探测 3 张候选就停', () async {
    final mock = _MockHttpAdapter(detailHtml: detailHtml);
    final adapter = await adapterWith(mock);

    expect(await adapter.fetchTorrentCover('1'), isNull);
    expect(mock.headRequests.length, 3);
  });

  test('简介首图可用：探测 1 张就短路返回', () async {
    final mock = _MockHttpAdapter(
      detailHtml: detailHtml,
      validHeadUrls: {'https://img1.example.com/a.jpg'},
    );
    final adapter = await adapterWith(mock);

    expect(
      await adapter.fetchTorrentCover('1'),
      'https://img1.example.com/a.jpg',
    );
    expect(mock.headRequests.length, 1);
  });

  test('封面探测不携带站点 Cookie，站点自身请求仍携带', () async {
    final config = siteConfig(cookie: 'session=secret-cookie');
    final mock = _MockHttpAdapter(detailHtml: detailHtml);
    final adapter = await adapterWith(mock, config: config);

    expect(await adapter.fetchTorrentCover('1'), isNull);
    expect(mock.headRequests.length, 3);

    final detailRequest = mock.requests.firstWhere(
      (options) => options.method == 'GET',
    );
    expect(detailRequest.headers['Cookie'], 'session=secret-cookie');
    for (final options in mock.requests.where(
      (options) => options.method == 'HEAD',
    )) {
      expect(options.headers.containsKey('Cookie'), isFalse);
      expect(options.headers['Cookie'], isNull);
    }
  });

  test('Cookie 只附加到站点同主机请求', () {
    const baseUrl = 'https://example.com/';
    expect(
      WebAdapterCore.shouldAttachCookie(
        Uri.parse('https://example.com/details.php'),
        baseUrl,
      ),
      isTrue,
    );
    expect(
      WebAdapterCore.shouldAttachCookie(
        Uri.parse('https://img1.example.com/a.jpg'),
        baseUrl,
      ),
      isFalse,
    );
    expect(
      WebAdapterCore.shouldAttachCookie(
        Uri.parse('https://example.com.evil.test/a.jpg'),
        baseUrl,
      ),
      isFalse,
    );
  });
}

class _MockHttpAdapter implements HttpClientAdapter {
  _MockHttpAdapter({required this.detailHtml, this.validHeadUrls = const {}});

  final String detailHtml;
  final Set<String> validHeadUrls;
  final List<String> headRequests = <String>[];
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.method == 'HEAD') {
      final url = options.uri.toString();
      headRequests.add(url);
      final ok = validHeadUrls.contains(url);
      return ResponseBody.fromString(
        '',
        ok ? 200 : 404,
        headers: {
          Headers.contentTypeHeader: ['image/jpeg'],
        },
      );
    }
    return ResponseBody.fromString(
      detailHtml,
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}