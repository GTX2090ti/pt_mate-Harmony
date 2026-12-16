import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../pages/torrent_detail_page.dart';
import '../utils/detail_page_route.dart';
import '../services/api/api_service.dart';
import '../services/downloader/disk_guard_service.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_models.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/single_download_flow.dart';
import '../services/local_download_service.dart';
import '../services/storage/storage_service.dart';
import '../utils/notification_helper.dart';
import '../widgets/torrent_download_dialog.dart';

/// 跨页复用的种子操作：打开详情、下载、收藏切换。
///
/// 聚合搜索页内保留了一套带批量进度的旧实现；这里收拢无批量状态场景
/// （免费中心等新页面）的通用流程。
abstract final class TorrentSiteActions {
  /// 打开种子详情页；返回后由调用方自行刷新列表状态。
  static Future<void> openDetail(
    BuildContext context,
    TorrentItem torrent,
    SiteConfig siteConfig,
  ) async {
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final downloaderConfigsData = await storage.loadDownloaderConfigs();
      final downloaderConfigs = downloaderConfigsData
          .map((configMap) => DownloaderConfig.fromJson(configMap))
          .toList();

      if (!context.mounted) return;
      await Navigator.of(context).push(
        DetailPageRoute(
          builder: (context) => TorrentDetailPage(
            torrentItem: torrent,
            siteFeatures: siteConfig.features,
            downloaderConfigs: downloaderConfigs,
            siteConfig: siteConfig,
          ),
        ),
      );
    } catch (e) {
      if (context.mounted) {
        NotificationHelper.showError(context, '打开详情失败: $e');
      }
    }
  }

  /// 生成下载令牌并弹出下载对话框，把任务发到选定的下载器。
  static Future<void> download(
    BuildContext context,
    TorrentItem torrent,
    SiteConfig siteConfig,
  ) async {
    try {
      final url = await ApiService.instance.genDlToken(
        id: torrent.id,
        url: torrent.downloadUrl,
        siteConfig: siteConfig,
      );

      if (!context.mounted) return;
      final result = await showDialog<Map<String, dynamic>>(
        context: context,
        builder: (_) => TorrentDownloadDialog(
          torrentName: torrent.name,
          downloadUrl: url,
          isGazelleSite: siteConfig.siteType.supportsGazelleDownloadToken,
        ),
      );

      if (result == null || !context.mounted) return;

      await dispatchSingleDownload(
        confirmed: (url: url, options: result),
        saveLocal: (downloadUrl) async {
          final savedPath = await LocalDownloadService.instance
              .downloadAndSaveTorrent(
                downloadUrl: downloadUrl,
                torrentName: torrent.name,
                siteConfig: siteConfig,
              );
          if (context.mounted && savedPath != null) {
            NotificationHelper.showInfo(context, '种子文件已保存到: $savedPath');
          }
        },
        enqueueRemote: (downloadUrl, options) async {
          final target = requireRemoteDownloadTarget(options);
          final clientConfig = target.clientConfig;

          var finalUrl = downloadUrl;
          if (siteConfig.siteType.supportsGazelleDownloadToken &&
              options['useToken'] == true &&
              !finalUrl.contains('usetoken=1')) {
            finalUrl += '&usetoken=1';
          }

          // 下载前磁盘检查（qBittorrent / Deluge 能给出磁盘剩余空间）
          if (clientConfig.type == DownloaderType.qbittorrent ||
              clientConfig.type == DownloaderType.deluge) {
            final diskConfig = await DiskGuardService.instance.loadConfig();
            final client = DownloaderService.instance.getClient(
              config: clientConfig,
              password: target.password,
            );
            final serverState = await client.getServerState() as dynamic;
            final freeBytes = serverState.freeSpaceOnDisk as int? ?? 0;
            final checkResult = await DiskGuardService.instance
                .checkBeforeDownload(
                  freeSpaceBytes: freeBytes,
                  downloadSizeBytes: torrent.sizeBytes,
                  config: diskConfig,
                );
            if (checkResult != null) {
              if (context.mounted) {
                NotificationHelper.showError(context, checkResult);
              }
              return;
            }
          }

          await DownloaderService.instance.addTask(
            config: clientConfig,
            password: target.password,
            params: AddTaskParams(
              url: finalUrl,
              category: options['category'] as String?,
              tags: options['tags'] as List<String>?,
              savePath: options['savePath'] as String?,
              autoTMM: options['autoTMM'] as bool?,
              startPaused: options['startPaused'] as bool?,
            ),
            siteConfig: siteConfig,
          );

          if (context.mounted) {
            NotificationHelper.showInfo(
              context,
              '已成功发送"${torrent.name}"到 ${clientConfig.name}',
            );
          }
        },
      );
    } catch (e) {
      if (context.mounted) {
        if (e.toString().contains('NEED_PURCHASE')) {
          showDialog(
            context: context,
            builder: (dialogContext) => AlertDialog(
              title: const Text('需要购买'),
              content: const Text('该种子为付费种子且您尚未购买，请先前往网页端购买后再下载。'),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('取消'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: const Text('知道了'),
                ),
              ],
            ),
          );
        } else {
          NotificationHelper.showError(context, '下载失败: $e');
        }
      }
    }
  }

  /// 切换收藏状态；失败时提示。
  static Future<void> toggleCollection(
    BuildContext context,
    TorrentItem torrent,
    SiteConfig siteConfig,
  ) async {
    final target = !torrent.collection;
    try {
      await ApiService.instance.toggleCollection(
        id: torrent.id,
        make: target,
        siteConfig: siteConfig,
      );
      torrent.collection = target;
      if (context.mounted) {
        NotificationHelper.showInfo(context, target ? '已收藏' : '已取消收藏');
      }
    } catch (e) {
      if (context.mounted) {
        NotificationHelper.showError(context, '收藏操作失败: $e');
      }
    }
  }
}
