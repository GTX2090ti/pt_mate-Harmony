import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/debug/web_debug_service.dart';
import 'package:pt_mate/services/logging/log_file_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = null;

  setUpAll(() {
    const channel = MethodChannel('plugins.flutter.io/path_provider');
    final dir = Directory.systemTemp.createTempSync('ptmate_web_debug_test_');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => dir.path);
  });

  tearDown(() => WebDebugService.instance.stop());

  Future<(HttpClient, String)> startService() async {
    final service = WebDebugService.instance;
    await service.stop();
    expect(await service.start(), isTrue);
    addTearDown(service.stop);
    final client = HttpClient();
    addTearDown(() => client.close(force: true));
    return (client, service.hostUrls.first);
  }

  test('Web 调试服务只接受请求头/Cookie 令牌，拒绝查询参数令牌', () async {
    final (client, base) = await startService();
    final service = WebDebugService.instance;
    final token = service.accessToken;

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

  test('日志接口 since 只返回新增行，游标越界时回退全量', () async {
    final (client, base) = await startService();
    final token = WebDebugService.instance.accessToken;

    Future<Map<String, dynamic>> getLogs({String? since}) async {
      final query = since == null ? '' : '?since=$since';
      final req = await client.getUrl(Uri.parse('${base}api/logs$query'));
      req.headers.set('X-Debug-Token', token);
      final resp = await req.close();
      final body = await utf8.decodeStream(resp);
      expect(resp.statusCode, HttpStatus.ok);
      return jsonDecode(body) as Map<String, dynamic>;
    }

    LogFileService.instance.append('incremental-line-1');
    LogFileService.instance.append('incremental-line-2');
    final initial = await getLogs();
    expect(initial['reset'], isTrue);
    final end = initial['memoryEnd'] as int;
    expect((initial['memory'] as List).last, contains('incremental-line-2'));

    LogFileService.instance.append('incremental-line-3');
    final delta = await getLogs(since: '$end');
    expect(delta['reset'], isFalse);
    expect(delta['memory'], hasLength(1));
    expect((delta['memory'] as List).single, contains('incremental-line-3'));

    final upToDate = await getLogs(since: '${delta['memoryEnd']}');
    expect(upToDate['reset'], isFalse);
    expect(upToDate['memory'], isEmpty);

    final stale = await getLogs(since: '-1');
    expect(stale['reset'], isTrue);
    expect((stale['memory'] as List), isNotEmpty);
  });
}
