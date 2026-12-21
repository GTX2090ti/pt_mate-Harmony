import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/backup_service.dart';
import 'package:pt_mate/utils/backup_crypto.dart';

import '../support/webdav_test_support.dart';

class _CapturingFilePicker extends FilePickerPlatform {
  String? savedFileName;
  Uint8List? savedBytes;

  @override
  Future<Uri?> saveFile({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    String? dialogTitle,
    String? initialDirectory,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileSaving,
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    savedFileName = fileName;
    savedBytes = bytes;
    return Uri.file('/tmp/$fileName');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late WebDAVTestHarness harness;
  late FilePickerPlatform originalPicker;
  late _CapturingFilePicker picker;

  setUp(() async {
    harness = WebDAVTestHarness();
    await harness.setUp();
    originalPicker = FilePickerPlatform.instance;
    picker = _CapturingFilePicker();
    FilePickerPlatform.instance = picker;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });

  tearDown(() async {
    FilePickerPlatform.instance = originalPicker;
    debugDefaultTargetPlatformOverride = null;
    await harness.tearDown();
  });

  test('local export encrypts backup and hides plaintext credentials', () async {
    final result = await BackupService(harness.storage).exportBackup(
      encryptionPassword: 'local-backup-pass',
    );

    expect(result, isNotNull);
    expect(picker.savedFileName, startsWith('backup_v'));
    final content = utf8.decode(picker.savedBytes!);
    expect(BackupCipher.isEnvelope(content), isTrue);
    expect(content, isNot(contains('"webdavConfig"')));
    expect(content, isNot(contains('"webdavPasswords"')));
    expect(content, isNot(contains('"downloaderPasswords"')));

    final decrypted = BackupCipher.decryptEnvelope(content, 'local-backup-pass');
    final backup = jsonDecode(decrypted) as Map<String, dynamic>;
    expect(backup['version'], BackupVersion.current);
  });

  test('local export without password remains readable plaintext', () async {
    final result = await BackupService(harness.storage).exportBackup();

    expect(result, isNotNull);
    final backup =
        jsonDecode(utf8.decode(picker.savedBytes!)) as Map<String, dynamic>;
    expect(backup['version'], BackupVersion.current);
  });
}
