import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';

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

  SiteConfig siteConfig() => SiteConfig(
    id: 'cover-probe-test',
    name: 'cover-probe-test',
    baseUrl: 'https://example.com/',
    siteType: SiteType.nexusphpweb,
    templateId: 'cover-probe-test',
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

  Future<NexusPHPWebAdapter> adapterWith(_MockHttpAdapter mock) async {
    final adapter = NexusPHPWebAdapter();
    await adapter.init(siteConfig());
    adapter.setCustomTemplate(template());
    adapter.debugUseDio(Dio()..httpClientAdapter = mock);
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
}

class _MockHttpAdapter implements HttpClientAdapter {
  _MockHttpAdapter({required this.detailHtml, this.validHeadUrls = const {}});

  final String detailHtml;
  final Set<String> validHeadUrls;
  final List<String> headRequests = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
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