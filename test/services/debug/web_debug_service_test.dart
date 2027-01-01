import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/debug/web_debug_service.dart';

void main() {
  tearDown(() => WebDebugService.instance.stop());

  test('Web 调试服务只接受请求头/Cookie 令牌，拒绝查询参数令牌', () async {
    final service = WebDebugService.instance;
    await service.stop();
    expect(await service.start(), isTrue);
    addTearDown(service.stop);

    final base = service.hostUrls.first;
    final token = service.accessToken;
    final client = HttpClient();
    addTearDown(() => client.close(force: true));

    Future<int> status(Uri uri, {Map<String, String>? headers}) async {
      final req = await client.getUrl(uri);
      headers?.forEach(req.headers.set);
      final resp = await req.close();
      await resp.drain<void>();
      return resp.statusCode;
    }

    // 页面外壳可直接打开，但敏感 API 必须携带令牌。
    expect(await status(Uri.parse(base)), HttpStatus.ok);
    expect(
      await status(Uri.parse('${base}api/logs?token=$token')),
      HttpStatus.unauthorized,
    );
    expect(
      await status(
        Uri.parse('${base}api/logs'),
        headers: {'X-Debug-Token': token},
      ),
      HttpStatus.ok,
    );
    expect(
      await status(
        Uri.parse('${base}api/logs'),
        headers: {'Cookie': 'ptm_debug_token=$token'},
      ),
      HttpStatus.ok,
    );
    expect(
      await status(
        Uri.parse('${base}api/logs'),
        headers: {'X-Debug-Token': 'wrong-token'},
      ),
      HttpStatus.unauthorized,
    );
  });
}
