/*
 * [移植适配-OHOS] file_picker 鸿蒙（OpenHarmony）实现
 *
 * file_picker 13.x 已改为联邦式：主包 file_picker 只做分发，各平台由独立包实现。
 * 上游没有 ohos 实现，这里按 android_file_picker 的形态补一个：
 *   - pubspec 里声明 `implements: file_picker` + ohos 平台 → 注册器会生成
 *     FilePickerOhos.registerWith()，把 FilePickerPlatform.instance 指过来
 *   - 具体能力仍走原来的 MethodChannel（miguelruivo.flutter.plugins.filepicker），
 *     接收端是 ohos/entry/src/main/ets/plugins/FilePickerOhos.ets
 *
 * 通道协议（与 ArkTS 侧一致）：
 *   'any'/'media'/'image'/'video'/'audio'/'custom'  → 选择文件
 *       入参 {allowMultipleSelection: bool, allowedExtensions?: List<String>}
 *       出参 null（取消）或 List<{name, path, size, identifier}>
 *   'save'   → 入参 {fileName, bytes}，出参 用户选择的 URI（取消为 null）
 *   'clear'  → 无临时文件，空操作
 *
 * 注意：ArkTS 侧会把用户选中的文件先复制进沙箱再返回真实路径，
 * 因为 Picker 给的是 file://docs/... 形式的 URI，dart:io 的 File() 读不了。
 */
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cross_file/cross_file.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/services.dart';

/// 鸿蒙的文件选择实现。
class FilePickerOhos extends FilePickerPlatform {
  /// 由生成的 dart_plugin_registrant 调用。
  static void registerWith() {
    FilePickerPlatform.instance = FilePickerOhos();
  }

  static const MethodChannel _channel = MethodChannel(
    'miguelruivo.flutter.plugins.filepicker',
    StandardMethodCodec(),
  );

  static String _methodForType(FileType type) {
    switch (type) {
      case FileType.any:
        return 'any';
      case FileType.media:
        return 'media';
      case FileType.image:
        return 'image';
      case FileType.video:
        return 'video';
      case FileType.audio:
        return 'audio';
      case FileType.custom:
        return 'custom';
    }
  }

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) {
    return _pick(
      type: type,
      allowedExtensions: allowedExtensions,
      multiple: true,
    );
  }

  @override
  Future<PlatformFile?> pickFile({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async {
    final files = await _pick(
      type: type,
      allowedExtensions: allowedExtensions,
      multiple: false,
    );
    return files.isEmpty ? null : files.first;
  }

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
    final location = await _channel.invokeMethod<String>('save', <String, dynamic>{
      'fileName': fileName,
      'bytes': bytes,
    });
    if (location == null || location.isEmpty) {
      return null;
    }
    return _parseLocation(location);
  }

  /// 原生侧返回用户选择的 URI（`file://docs/...`）；兼容返回普通路径的旧实现。
  static Uri _parseLocation(String location) {
    // Windows 盘符路径（C:\... 或 C:/...）会被 Uri.tryParse 误判为 scheme 'c'，
    // 直接当作本地文件路径处理。
    if (RegExp(r'^[A-Za-z]:[\\/]').hasMatch(location)) {
      return Uri.file(location);
    }
    final parsed = Uri.tryParse(location);
    if (parsed != null && parsed.hasScheme && parsed.scheme != 'file') {
      return parsed;
    }
    if (location.startsWith('file://')) {
      // file://docs/... 的 authority 是文档提供方，不是主机名；原样保留。
      final parsedFile = Uri.tryParse(location);
      if (parsedFile != null && parsedFile.host.isNotEmpty && parsedFile.host != 'localhost') {
        return parsedFile;
      }
    }
    return Uri.file(location);
  }

  @override
  Future<void> clearTemporaryFiles() async {
    try {
      await _channel.invokeMethod<dynamic>('clear');
    } on MissingPluginException {
      // 不影响调用方：本实现的临时文件落在沙箱，由系统回收。
    }
  }

  Future<List<PlatformFile>> _pick({
    required FileType type,
    required List<String>? allowedExtensions,
    required bool multiple,
  }) async {
    final raw = await _channel.invokeMethod<dynamic>(
      _methodForType(type),
      <String, dynamic>{
        'allowMultipleSelection': multiple,
        if (allowedExtensions != null && allowedExtensions.isNotEmpty)
          'allowedExtensions': allowedExtensions,
      },
    );
    if (raw is! List) {
      return const <PlatformFile>[];
    }

    final files = <PlatformFile>[];
    for (final item in raw) {
      if (item is! Map) {
        continue;
      }
      final map = item.map((key, value) => MapEntry(key.toString(), value));
      final path = map['path']?.toString();
      if (path == null || path.isEmpty) {
        continue;
      }
      final size = map['size'];
      files.add(
        OhosPlatformFile(
          name: map['name']?.toString() ?? path.split('/').last,
          path: path,
          size: size is num ? size.toInt() : null,
        ),
      );
    }
    return files;
  }
}

/// [PlatformFile] 在 4.x 是抽象基类，这里给出基于 dart:io 的实现。
final class OhosPlatformFile extends PlatformFile {
  OhosPlatformFile({required this.name, required String path, this.size})
    : uri = Uri.file(path);

  @override
  final String name;

  @override
  final Uri uri;

  /// 原生侧已经给出文件大小，省掉一次 stat。
  final int? size;

  @override
  XFile get xFile => XFile(uri.toFilePath(), name: name);

  @override
  int? lengthSync() => size ?? File(uri.toFilePath()).lengthSync();

  @override
  Future<int?> length() async => size ?? await File(uri.toFilePath()).length();

  @override
  Future<Uint8List> readAsBytes() => File(uri.toFilePath()).readAsBytes();

  @override
  Stream<Uint8List> readAsByteStream() =>
      File(uri.toFilePath()).openRead().map(Uint8List.fromList);
}