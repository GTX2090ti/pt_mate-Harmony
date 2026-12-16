import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:pt_mate/utils/notification_helper.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/update_service.dart';

/// 版本更新提示。
///
/// 鸿蒙版只做「检查版本 + 打开 Releases」：应用内下载、安装权限申请与安装器
/// 唤起依赖 Android 专属平台通道，已随 Android 平台壳一并移除。
class UpdateNotificationDialog extends StatelessWidget {
  final UpdateCheckResult updateResult;

  const UpdateNotificationDialog({super.key, required this.updateResult});

  /// 服务端没给下载地址时，兜底到鸿蒙仓库的 Releases 页。
  static const String _releasesUrl =
      'https://github.com/GTX2090ti/pt_mate-Harmony/releases';

  /// 显示更新通知对话框
  static Future<void> show(
    BuildContext context,
    UpdateCheckResult updateResult,
  ) {
    return showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (BuildContext context) {
        return UpdateNotificationDialog(updateResult: updateResult);
      },
    );
  }

  String get _downloadUrl {
    final url = updateResult.downloadUrl;
    return (url == null || url.isEmpty) ? _releasesUrl : url;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          Icon(
            Icons.system_update,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(width: 8),
          const Text('发现新版本'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (updateResult.latestVersion != null) ...[
              Text(
                '最新版本: ${updateResult.latestVersion}',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
            ],
            if (updateResult.releaseNotes != null &&
                updateResult.releaseNotes!.isNotEmpty) ...[
              Text(
                '更新内容:',
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Container(
                width: double.maxFinite,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: MarkdownBody(
                  data: updateResult.releaseNotes!,
                  onTapLink: (text, href, title) {
                    if (href == null) return;
                    unawaited(_launch(href));
                  },
                ),
              ),
            ] else ...[
              Text(
                '建议更新到最新版本以获得更好的体验和最新功能。',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ],
          ],
        ),
      ),
      actionsAlignment: MainAxisAlignment.spaceBetween,
      actions: [
        TextButton(
          onPressed: () => _onNeverRemindPressed(context),
          style: TextButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          child: const Text('永不提醒'),
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              style: TextButton.styleFrom(
                side: BorderSide(
                  color: Theme.of(context).colorScheme.outline,
                  width: 1.0,
                ),
              ),
              child: const Text('稍后提醒'),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: () => _onOpenReleasesPressed(context),
              child: const Text('打开 Releases'),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _onNeverRemindPressed(BuildContext context) async {
    await UpdateService.instance.setAutoUpdateDialogSuppressed(true);
    if (!context.mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _onOpenReleasesPressed(BuildContext context) async {
    final navigator = Navigator.of(context);
    final launched = await _launch(_downloadUrl);
    if (!context.mounted) return;
    if (!launched) {
      NotificationHelper.showInfo(context, '当前平台无法唤起浏览器，链接已复制到剪贴板');
    }
    navigator.pop();
  }

  /// 唤起外部浏览器；失败时退化为复制链接。
  ///
  /// 鸿蒙没有 url_launcher 的原生实现，[canLaunchUrl] / [launchUrl] 必然失败，
  /// 由调用方提示用户到剪贴板里取地址。
  Future<bool> _launch(String url) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return true;
      }
    } catch (_) {
      // 交给下面的剪贴板兜底
    }

    try {
      await Clipboard.setData(ClipboardData(text: url));
    } catch (_) {
      return false;
    }
    return false;
  }
}
