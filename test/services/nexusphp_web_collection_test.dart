import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/api/nexusphp_web_adapter.dart';
import 'package:pt_mate/services/api/web_adapter.dart';

/// 回归：取消收藏不能因为站点模板没写 `unCollect` 就直接抛错。
///
/// NexusPHP 站点常见的 `bookmark.php?torrentid=` 是「切换」语义，历史模板
/// 只配置了 `collect`，取消收藏一直复用该配置。若强制要求 `unCollect`，
/// 所有未单独声明的 NexusPHPWeb 站点都会卡在「已收藏」状态。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  SiteConfig siteConfig() => const SiteConfig(
    id: 'favorite-regression',
    name: 'favorite-regression',
    baseUrl: 'https://example.com/',
    siteType: SiteType.nexusphpweb,
  );

  Future<(NexusPHPWebAdapter, _RecordingHttpAdapter)> buildAdapter(
    Map<String, dynamic> request,
  ) async {
    final adapter = NexusPHPWebAdapter();
    await adapter.init(siteConfig());
    adapter.setCustomTemplate(
      SiteConfigTemplate(
        id: 'favorite-regression',
        name: 'favorite-regression',
        baseUrls: const ['https://example.com/'],
        siteType: SiteType.nexusphpweb,
        request: request,
      ),
    );
    final http = _RecordingHttpAdapter();
    final site = siteConfig();
    final dio = WebAdapterCore.createCookieDio(site)..httpClientAdapter = http;
    adapter.debugUseDio(dio);
    return (adapter, http);
  }

  final toggleOnlyRequest = <String, dynamic>{
    'collect': {
      'path': '/bookmark.php',
      'method': 'GET',
      'params': {'torrentid': '{torrentId}'},
    },
  };

  test('模板缺少 unCollect 时，取消收藏回退到 collect（bookmark.php 切换语义）', () async {
    final (adapter, http) = await buildAdapter(toggleOnlyRequest);

    await adapter.toggleCollection(torrentId: '42', make: true);
    await adapter.toggleCollection(torrentId: '42', make: false);

    expect(http.requests, hasLength(2));
    for (final request in http.requests) {
      expect(request.method, 'GET');
      expect(request.uri.path, '/bookmark.php');
      expect(request.uri.queryParameters['torrentid'], '42');
    }
  });

  test('模板声明 unCollect 时，取消收藏走 unCollect 请求', () async {
    final (adapter, http) = await buildAdapter({
      'collect': {
        'path': '/bookmark.php',
        'method': 'GET',
        'params': {'torrentid': '{torrentId}'},
      },
      'unCollect': {
        'path': '/takedelbookmarks.php',
        'method': 'POST',
        'headers': {'Content-Type': 'application/x-www-form-urlencoded'},
        'params': {'delbookmark[]': '{torrentId}'},
      },
    });

    await adapter.toggleCollection(torrentId: '42', make: false);

    expect(http.requests, hasLength(1));
    expect(http.requests.single.method, 'POST');
    expect(http.requests.single.uri.path, '/takedelbookmarks.php');
    expect(http.bodies.single, contains('delbookmark'));
    expect(http.bodies.single, contains('42'));
  });

  test('模板未配置收藏请求时，取消收藏仍按默认 bookmark.php 发出切换请求', () async {
    final (adapter, http) = await buildAdapter(const {});

    await adapter.toggleCollection(torrentId: '42', make: false);

    expect(http.requests, hasLength(1));
    expect(http.requests.single.uri.path, '/bookmark.php');
    expect(http.requests.single.uri.queryParameters['torrentid'], '42');
  });
}

class _RecordingHttpAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = <RequestOptions>[];
  final List<String> bodies = <String>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    var body = '';
    if (requestStream != null) {
      final chunks = <int>[];
      await for (final chunk in requestStream) {
        chunks.addAll(chunk);
      }
      body = String.fromCharCodes(chunks);
    }
    bodies.add(body);
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: ['text/html; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
