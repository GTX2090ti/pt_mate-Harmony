import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/app.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel = MethodChannel(
    'plugins.it_nomads.com/flutter_secure_storage',
  );
  final storage = StorageService.instance;
  final secureValues = <String, String>{};

  setUp(() async {
    secureValues.clear();
    SharedPreferences.setMockInitialValues({});
    storage.resetForTest();
    storage.overridePlatformForTest(TargetPlatform.iOS);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async {
          final arguments = call.arguments as Map<dynamic, dynamic>?;
          final key = arguments?['key'] as String?;
          switch (call.method) {
            case 'write':
              secureValues[key!] = arguments!['value'] as String;
              return null;
            case 'read':
              return key == null ? null : secureValues[key];
            case 'delete':
              secureValues.remove(key);
              return null;
            case 'readAll':
              return Map<String, String>.from(secureValues);
            default:
              return null;
          }
        });
    await storage.initializeSecureStorage();
  });

  tearDown(() async {
    await storage.waitForPendingSecureStorageCleanup();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, null);
    storage.resetForTest();
  });

  test('切换站点写入持久化，重建 AppState 后恢复所选站点', () async {
    final sites = [
      SiteConfig(id: 'site-a', name: '站点 A', baseUrl: 'https://a.example/'),
      SiteConfig(id: 'site-b', name: '站点 B', baseUrl: 'https://b.example/'),
    ];
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      StorageKeys.siteConfigs,
      jsonEncode(sites.map((site) => site.toJson()).toList()),
    );
    await prefs.setString(StorageKeys.activeSiteId, 'site-a');

    Future<AppState> startAppState() async {
      final state = AppState();
      state.overrideAutomaticSyncChecksForTest(
        webDav: () async {},
        cookieCloud: () async {},
      );
      await state.loadInitial();
      return state;
    }

    final first = await startAppState();
    expect(first.site?.id, 'site-a');

    await first.setActiveSite('site-b');
    expect(first.site?.id, 'site-b');
    expect(await storage.getActiveSiteId(), 'site-b');
    expect(prefs.getString(StorageKeys.activeSiteId), 'site-b');
    first.dispose();

    // 模拟重启：新建 AppState 从同一份持久化数据重新加载。
    final restarted = await startAppState();
    expect(restarted.site?.id, 'site-b');
    restarted.dispose();
  });
}
