import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:file_picker_ohos/file_picker_ohos.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/backup_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';

const MethodChannel _ohosFilePickerChannel = MethodChannel(
  'miguelruivo.flutter.plugins.filepicker',
  StandardMethodCodec(),
);

/// Covers the ohos adapter of file_picker, which the app relies on for backup
/// import/export. The package is only wired up when flutter's plugin discovery
/// sees it in the app's `dependencies` graph, so this test also pins the
/// behaviour of the adapter itself.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FilePickerPlatform originalPicker;
  late Directory tempDir;
  final service = BackupService(StorageService.instance);

  setUp(() {
    originalPicker = FilePickerPlatform.instance;
    FilePickerPlatform.instance = FilePickerOhos();
    tempDir = Directory.systemTemp.createTempSync('ptmate_backup_test');
  });

  tearDown(() {
    FilePickerPlatform.instance = originalPicker;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ohosFilePickerChannel, null);
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  void mockPicker(Future<Object?> Function(MethodCall call) handler) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_ohosFilePickerChannel, (call) => handler(call));
  }

  test('imports a backup that the ohos picker copied into the sandbox', () async {
    final backupFile = File('${tempDir.path}/backup_v1.4.0.json');
    backupFile.writeAsStringSync(
      jsonEncode({
        'version': BackupVersion.current,
        'timestamp': '2026-12-12T08:46:19.000Z',
        'appVersion': '2.29.9',
        'data': {'name': '鸿蒙备份'},
      }),
    );

    mockPicker((call) async {
      expect(call.method, 'custom');
      return <Map<String, Object>>[
        {
          'name': 'backup_v1.4.0.json',
          'path': backupFile.path,
          'size': backupFile.lengthSync(),
          'identifier': 'file://docs/backup_v1.4.0.json',
        },
      ];
    });

    final backup = await service.importBackup();

    expect(backup, isNotNull);
    expect(backup!.version, BackupVersion.current);
    expect(backup.data['name'], '鸿蒙备份');
  });

  test('reports a cancelled import as no backup', () async {
    mockPicker((call) async => null);

    expect(await service.importBackup(), isNull);
  });

  test('exports through the ohos picker and returns the written location', () async {
    final written = <String, Object?>{};
    mockPicker((call) async {
      expect(call.method, 'save');
      written['fileName'] = call.arguments['fileName'];
      written['bytes'] = call.arguments['bytes'];
      return '${tempDir.path}/backup_v1.4.0.json';
    });

    final uri = await FilePicker.saveFile(
      fileName: 'backup_v1.4.0.json',
      bytes: Uint8List.fromList(utf8.encode('{"data":{}}')),
    );

    expect(uri, isNotNull);
    expect(
      uri!.toFilePath(),
      Uri.file('${tempDir.path}/backup_v1.4.0.json').toFilePath(),
    );
    expect(written['fileName'], 'backup_v1.4.0.json');
    expect(
      utf8.decode((written['bytes']! as Uint8List)),
      '{"data":{}}',
    );
  });

  test('propagates the user-selected ohos document URI', () async {
    // 原生侧现在返回用户实际保存位置（file://docs/...），而不是沙箱临时副本。
    mockPicker((call) async => 'file://docs/storage/Users/current/backup.json');

    final uri = await FilePicker.saveFile(
      fileName: 'backup.json',
      bytes: Uint8List.fromList(utf8.encode('{}')),
    );

    expect(uri, Uri.parse('file://docs/storage/Users/current/backup.json'));
  });
}
