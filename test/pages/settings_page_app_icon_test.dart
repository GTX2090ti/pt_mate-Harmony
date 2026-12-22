import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:pt_mate/pages/settings_page.dart';
import 'package:pt_mate/services/ohos_app_icon_service.dart';
import 'package:pt_mate/services/settings/display_settings_manager.dart';
import 'package:pt_mate/services/storage/android_secure_storage_profile_resolver.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:pt_mate/services/theme/theme_manager.dart';
import 'package:pt_mate/widgets/pigeon.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const profileChannel = MethodChannel('pt_mate/secure_storage_profile');
  final storage = StorageService.instance;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void mockAppIcon(Future<Object?> Function(MethodCall call) handler) {
    messenger.setMockMethodCallHandler(OhosAppIconService.channel, handler);
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage.resetForTest();
    storage.overridePlatformForTest(TargetPlatform.android);
    storage.overrideAndroidSecureStorageProfileForTest(
      AndroidSecureStorageProfile.plaintext,
    );
    OhosAppIconService.debugPlatformSupportedOverride = true;
    messenger.setMockMethodCallHandler(profileChannel, (_) async => null);
    await storage.initializeSecureStorage();
  });

  tearDown(() {
    OhosAppIconService.debugPlatformSupportedOverride = null;
    messenger.setMockMethodCallHandler(profileChannel, null);
    messenger.setMockMethodCallHandler(OhosAppIconService.channel, null);
    storage.resetForTest();
  });

  Future<void> pumpSettings(WidgetTester tester) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ThemeManager>(
            create: (_) => ThemeManager(storage),
          ),
          ChangeNotifierProvider<DisplaySettingsManager>(
            create: (_) => DisplaySettingsManager(storage),
          ),
          Provider<StorageService>.value(value: storage),
        ],
        child: const MaterialApp(home: SettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollToAppIcon(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('app-icon-choice-legacy')),
      150,
      scrollable: find.descendant(
        of: find.byType(ListView).last,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder checkIn(String id) => find.descendant(
    of: find.byKey(ValueKey('app-icon-choice-$id')),
    matching: find.byType(PigeonCheck),
  );

  testWidgets('设置页展示应用图标选项并同步系统当前图标', (tester) async {
    mockAppIcon((call) async {
      expect(call.method, 'getState');
      return <String, Object>{'current': 'legacy'};
    });
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    expect(find.text('应用图标'), findsOneWidget);
    expect(find.text('新图标'), findsOneWidget);
    expect(find.text('老图标'), findsOneWidget);
    expect(find.text('3.0 信鸽'), findsOneWidget);
    expect(find.text('2.x 蓝底 PT'), findsOneWidget);
    expect(checkIn('legacy'), findsOneWidget);
    expect(checkIn('pigeon'), findsNothing);
    expect(await storage.loadAppIcon(), 'legacy');
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换老图标调用原生并持久化，桌面图标提示可见', (tester) async {
    final calls = <MethodCall>[];
    mockAppIcon((call) async {
      calls.add(call);
      if (call.method == 'getState') {
        return <String, Object>{'current': ''};
      }
      if (call.method == 'setIcon') {
        expect(call.arguments, <String, Object>{'alternateName': 'legacy'});
        return null;
      }
      throw PlatformException(code: 'BAD', message: 'unexpected ${call.method}');
    });
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    expect(checkIn('pigeon'), findsOneWidget);
    expect(find.textContaining('桌面图标立即变更'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('app-icon-choice-legacy')));
    await tester.pumpAndSettle();

    expect(calls.map((c) => c.method), contains('setIcon'));
    expect(checkIn('legacy'), findsOneWidget);
    expect(checkIn('pigeon'), findsNothing);
    expect(await storage.loadAppIcon(), 'legacy');
    expect(find.textContaining('已切换为老图标'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('切回新图标时向原生传空名称取消备用图标', (tester) async {
    final calls = <MethodCall>[];
    mockAppIcon((call) async {
      calls.add(call);
      if (call.method == 'getState') {
        return <String, Object>{'current': 'legacy'};
      }
      if (call.method == 'setIcon') {
        expect(call.arguments, <String, Object>{'alternateName': ''});
        return null;
      }
      return null;
    });
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    expect(checkIn('legacy'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-icon-choice-pigeon')));
    await tester.pumpAndSettle();

    expect(checkIn('pigeon'), findsOneWidget);
    expect(await storage.loadAppIcon(), 'pigeon');
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('原生切换失败时展示可读错误并保持原图标', (tester) async {
    mockAppIcon((call) async {
      if (call.method == 'getState') {
        return <String, Object>{'current': ''};
      }
      if (call.method == 'setIcon') {
        throw PlatformException(
          code: 'SET_FAILED',
          message: '系统拒绝设置图标',
        );
      }
      return null;
    });
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    expect(checkIn('pigeon'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('app-icon-choice-legacy')));
    await tester.pumpAndSettle();

    final error = tester.widget<Text>(find.byKey(const ValueKey('app-icon-error')));
    expect(error.data, '系统拒绝设置图标');
    // 失败后仍保持原来的新图标，且不写入失败选项
    expect(checkIn('pigeon'), findsOneWidget);
    expect(checkIn('legacy'), findsNothing);
    expect(await storage.loadAppIcon(), 'pigeon');

    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('应用图标选项紧凑展示且两选项对齐', (tester) async {
    mockAppIcon((call) async => <String, Object>{'current': 'pigeon'});
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    final legacyPreview = find.byKey(const ValueKey('app-icon-preview-legacy'));
    final pigeonPreview = find.byKey(const ValueKey('app-icon-preview-pigeon'));
    expect(tester.getSize(legacyPreview), const Size(44, 44));
    expect(tester.getSize(pigeonPreview), const Size(44, 44));
    expect(
      tester.getTopLeft(legacyPreview).dy,
      tester.getTopLeft(pigeonPreview).dy,
    );

    final legacyTile = find.byKey(const ValueKey('app-icon-choice-legacy'));
    final pigeonTile = find.byKey(const ValueKey('app-icon-choice-pigeon'));
    expect(tester.getSize(legacyTile).height, lessThanOrEqualTo(64));
    expect(
      tester.getSize(legacyTile).height,
      tester.getSize(pigeonTile).height,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('原生读取状态失败时展示可读错误并使用默认新图标', (tester) async {
    mockAppIcon((call) async {
      if (call.method == 'getState') {
        throw PlatformException(
          code: 'UNSUPPORTED',
          message: '当前系统版本不支持切换应用图标',
        );
      }
      return null;
    });
    await pumpSettings(tester);
    await scrollToAppIcon(tester);

    final error = tester.widget<Text>(find.byKey(const ValueKey('app-icon-error')));
    expect(error.data, '当前系统版本不支持切换应用图标');
    expect(checkIn('pigeon'), findsOneWidget);
    expect(checkIn('legacy'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
