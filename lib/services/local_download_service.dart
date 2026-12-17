import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import '../utils/file_picker_utils.dart';
import 'downloader/torrent_file_downloader_mixin.dart';
import 'network/network_timeout_settings.dart';
import 'storage/storage_service.dart';

/// 本地下载服务
///
/// 提供种子文件下载并保存到本地设备的功能。
class LocalDownloadService with TorrentFileDownloaderMixin {
  static final LocalDownloadService instance = LocalDownloadService._();

  LocalDownloadService._();

  late final Dio _dio = NetworkTimeoutSettings.instance.createDio();

  /// 下载单个种子文件并保存到本地。
  Future<String?> downloadAndSaveTorrent({
    required String downloadUrl,
    required String torrentName,
    SiteConfig? siteConfig,
  }) async {
    try {
      final torrentData = await _downloadTorrentData(
        downloadUrl,
        siteConfig: siteConfig,
      );
      final fileName = _buildTorrentFileName(torrentName);

      return await _saveWithPicker(fileName, torrentData);
    } catch (e) {
      if (kDebugMode) {
        print('下载种子文件失败: $e');
      }
      rethrow;
    }
  }

  /// 批量下载种子文件并保存到本地。
  ///
  /// 多个种子打包成 zip 后通过保存面板导出。
  Future<BatchLocalDownloadResult> batchDownloadAndSave({
    required List<TorrentDownloadItem> items,
    void Function(int current, int total, String? currentName)? onProgress,
  }) async {
    try {
      final savePath = await _batchDownloadAndSaveAsZipWithPicker(
        items: items,
        onProgress: onProgress,
      );

      return BatchLocalDownloadResult(
        displayPath: savePath,
        savedCount: savePath == null ? 0 : items.length,
        failedItems: const [],
        usedZipFallback: true,
      );
    } catch (e) {
      if (kDebugMode) {
        print('批量下载种子文件失败: $e');
      }
      rethrow;
    }
  }

  Future<String?> _batchDownloadAndSaveAsZipWithPicker({
    required List<TorrentDownloadItem> items,
    void Function(int current, int total, String? currentName)? onProgress,
  }) async {
    final archive = Archive();

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      onProgress?.call(i + 1, items.length, item.torrentName);

      try {
        final torrentData = await _downloadTorrentData(
          item.downloadUrl,
          siteConfig: item.siteConfig,
        );
        final fileName = _buildTorrentFileName(item.torrentName);

        String uniqueFileName = fileName;
        int counter = 1;
        while (archive.files.any((f) => f.name == uniqueFileName)) {
          final nameWithoutExt = fileName.replaceAll('.torrent', '');
          uniqueFileName = '$nameWithoutExt ($counter).torrent';
          counter++;
        }

        archive.addFile(
          ArchiveFile(uniqueFileName, torrentData.length, torrentData),
        );
      } catch (e) {
        if (kDebugMode) {
          print('批量下载失败 [${item.torrentName}]: $e');
        }
      }
    }

    if (archive.files.isEmpty) {
      throw Exception('没有成功下载任何种子文件');
    }

    final zipData = ZipEncoder().encode(archive);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return _saveWithPicker('torrents_$timestamp.zip', zipData);
  }

  Future<List<int>> _downloadTorrentData(
    String downloadUrl, {
    SiteConfig? siteConfig,
  }) async {
    final torrentData = await downloadTorrentFileCommon(
      _dio,
      downloadUrl,
      siteConfig: siteConfig,
    );

    if (torrentData.isEmpty) {
      throw Exception('下载的种子文件为空');
    }

    if (!_isValidTorrentData(torrentData)) {
      throw Exception('下载的文件不是有效的种子文件（可能是HTML登录页面）');
    }

    return torrentData;
  }

  bool _isValidTorrentData(List<int> data) {
    if (data.isEmpty) return false;
    return data.first == 100; // ASCII 'd'
  }

  String _buildTorrentFileName(String torrentName) {
    String fileName = torrentName;
    if (!fileName.toLowerCase().endsWith('.torrent')) {
      fileName = '$fileName.torrent';
    }
    return _sanitizeFileName(fileName);
  }

  Future<String?> _saveWithPicker(String fileName, List<int> data) async {
    final initialDirectory = await _resolveInitialDirectory();
    final savedUri = await FilePicker.saveFile(
      dialogTitle: '保存种子文件',
      fileName: fileName,
      initialDirectory: initialDirectory,
      bytes: Uint8List.fromList(data),
    );
    // 鸿蒙返回的是用户选择的文档 URI，直接 toFilePath() 会把 authority 丢掉。
    final result = savedUri == null ? null : filePickerLocation(savedUri);

    if (result == null) {
      return null;
    }

    await _rememberSaveDirectory(result);

    if (Platform.isLinux) {
      final file = File(result);
      await file.writeAsBytes(data);
    }

    return result;
  }

  Future<String?> _resolveInitialDirectory() async {
    final lastDirectory = await StorageService.instance
        .loadLocalDownloadLastDirectory();
    if (lastDirectory != null && Directory(lastDirectory).existsSync()) {
      return lastDirectory;
    }

    if (Platform.isLinux) {
      return Platform.environment['HOME'] ?? Directory.current.path;
    }

    return null;
  }

  Future<void> _rememberSaveDirectory(String filePath) async {
    final directory = File(filePath).parent.path;
    await StorageService.instance.saveLocalDownloadLastDirectory(directory);
  }

  String _sanitizeFileName(String fileName) {
    return fileName
        .replaceAll('/', '_')
        .replaceAll('\\', '_')
        .replaceAll(':', '_')
        .replaceAll('*', '_')
        .replaceAll('?', '_')
        .replaceAll('"', '_')
        .replaceAll('<', '_')
        .replaceAll('>', '_')
        .replaceAll('|', '_');
  }
}

class BatchLocalDownloadResult {
  final String? displayPath;
  final int savedCount;
  final List<BatchLocalDownloadFailure> failedItems;
  final bool usedZipFallback;

  const BatchLocalDownloadResult({
    required this.displayPath,
    required this.savedCount,
    required this.failedItems,
    required this.usedZipFallback,
  });

  int get failedCount => failedItems.length;
}

class BatchLocalDownloadFailure {
  final String? itemId;
  final String torrentName;
  final String error;

  const BatchLocalDownloadFailure({
    required this.itemId,
    required this.torrentName,
    required this.error,
  });
}

/// 种子下载项数据类。
class TorrentDownloadItem {
  final String? id;
  final String downloadUrl;
  final String torrentName;
  final SiteConfig? siteConfig;

  const TorrentDownloadItem({
    this.id,
    required this.downloadUrl,
    required this.torrentName,
    this.siteConfig,
  });
}
