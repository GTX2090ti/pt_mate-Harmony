import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter/foundation.dart';
import 'package:share_plus/share_plus.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';

import '../services/storage/storage_service.dart';
import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/theme/theme_manager.dart';
import '../services/theme/app_tokens.dart';
import '../services/ohos_app_icon_service.dart';
import '../widgets/pigeon.dart';
import '../widgets/network_timeout_settings_tile.dart';
import '../widgets/responsive_layout.dart';
import '../services/logging/log_file_service.dart';
import '../services/logging/app_log.dart';
import 'backup_restore_page.dart';
import 'aggregate_search_settings_page.dart';
import 'downloader_settings_page.dart';
import 'network_settings_page.dart';
import 'cookie_cloud_page.dart';
import '../services/debug/web_debug_service.dart';

import 'package:pt_mate/utils/notification_helper.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const ResponsiveLayout(
      currentRoute: '/settings',
      appBar: PigeonHeader(title: '设置'),
      body: _SettingsBody(),
    );
  }
}

class _SecureFallbackConflictWarning extends StatelessWidget {
  const _SecureFallbackConflictWarning();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: StorageService.instance.hasSecureStorageFallbackConflict(),
      builder: (context, snapshot) {
        if (snapshot.data != true) return const SizedBox.shrink();
        final colors = Theme.of(context).colorScheme;
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Card(
            color: colors.errorContainer,
            child: ListTile(
              leading: Icon(Icons.warning_amber_rounded, color: colors.error),
              title: const Text('检测到明文降级数据冲突'),
              subtitle: const Text(
                '安全存储中的值已继续使用，冲突的明文副本没有被覆盖或删除。请重新保存相关密码或同步配置，确认后再清理旧副本。',
              ),
            ),
          ),
        );
      },
    );
  }
}

class _AndroidPlaintextStorageWarning extends StatelessWidget {
  const _AndroidPlaintextStorageWarning();

  @override
  Widget build(BuildContext context) {
    if (StorageService.instance.secureStorageProfile !=
        SecureStorageProfile.androidPlaintextFallback) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        color: colors.errorContainer,
        child: ListTile(
          leading: Icon(Icons.warning_amber_rounded, color: colors.error),
          title: const Text('Android 明文凭据存储'),
          subtitle: const Text(
            '此设备未通过 OAEP+GCM 能力检查。Cookie、API Key 和密码正以明文保存在仅限本应用的本地存储中，请勿导出或共享应用数据。',
          ),
        ),
      ),
    );
  }
}

// 查询分类配置已移至站点配置中，请在服务器设置页面进行配置

class _SettingsBody extends StatelessWidget {
  const _SettingsBody();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = theme.textTheme.titleMedium?.copyWith(
      fontSize: 18,
      fontWeight: FontWeight.w700,
    );
    return Theme(
      data: theme.copyWith(
        cardTheme: theme.cardTheme.copyWith(margin: EdgeInsets.zero),
        listTileTheme: theme.listTileTheme.copyWith(
          iconColor: theme.colorScheme.onSurface,
          titleTextStyle: theme.textTheme.titleMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          minLeadingWidth: 22,
          horizontalTitleGap: 12,
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          const _AndroidPlaintextStorageWarning(),
          const _SecureFallbackConflictWarning(),
          Text('外观', style: heading),
          const SizedBox(height: 8),
          const _AppearanceCard(),
          if (OhosAppIconService.isSupportedPlatform) ...[
            const SizedBox(height: 12),
            const _AppIconCard(),
          ],
          const SizedBox(height: 16),
          // 下载器设置
          Text('下载器', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.download_outlined),
                  title: const Text('下载器配置'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const DownloaderSettingsPage(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const _AutoAddSiteTagTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const _ActiveOnlyDownloadTile(),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 显示设置
          Text('显示', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                _AutoLoadImagesTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _ShowCoverImagesTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const _DisplayTagSettingsTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const _TorrentSwipeModeTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                const _DetailActionsModeTile(),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 聚合搜索设置
          Text('聚合搜索', style: heading),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              leading: const Icon(Icons.search),
              title: const Text('聚合搜索设置'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (context) => const AggregateSearchSettingsPage(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 16),

          // 网络设置
          Text('网络设置', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                const NetworkTimeoutSettingsTile(),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.language),
                  title: const Text('网络代理设置'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const NetworkSettingsPage(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // 备份恢复
          Text('数据管理', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.backup),
                  title: const Text('备份与恢复'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (context) => const BackupRestorePage(),
                      ),
                    );
                  },
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                FutureBuilder<CookieCloudConfig>(
                  future: StorageService.instance.loadCookieCloudConfig(),
                  builder: (context, snapshot) {
                    final config = snapshot.data;
                    final subtitle = config?.lastSyncAt == null
                        ? '同步浏览器 Cookie，支持自动静默同步'
                        : '上次同步 ${config!.lastSyncAt!.toLocal().toString().substring(0, 16)}';
                    return ListTile(
                      leading: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          const Icon(Icons.cloud_sync),
                          if (config?.lastSyncAt == null)
                            Positioned(
                              right: -1,
                              top: -1,
                              child: Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.error,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                      title: const Text('Cookie Cloud 同步'),
                      subtitle: Text(subtitle),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (context) => const CookieCloudPage(),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          // 查询条件配置已移至站点配置中，可在站点配置页面管理
          // 日志与诊断（底部）
          const SizedBox(height: 8),
          Text('调试与诊断', style: heading),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: const [
                _LogToFileTile(),
                Divider(height: 1, indent: 16, endIndent: 16),
                _ExportLogsTile(),
                Divider(height: 1, indent: 16, endIndent: 16),
                _ClearLogsTile(),
                Divider(height: 1, indent: 16, endIndent: 16),
                _WebDebugToggleTile(),
              ],
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class _AppearanceCard extends StatelessWidget {
  const _AppearanceCard();

  @override
  Widget build(BuildContext context) {
    final manager = context.watch<ThemeManager>();
    return Card(
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
            child: Row(
              children: [
                for (final theme in PigeonTheme.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: _ThemeChoice(
                        theme: theme,
                        selected: theme == manager.selection,
                        onTap: () => manager.select(theme),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const Divider(indent: 16, endIndent: 16),
          SwitchListTile(
            secondary: const Icon(Icons.dark_mode_outlined),
            title: const Text('跟随系统深色模式'),
            subtitle: const Text(
              '系统开启深色模式时使用月夜',
              style: TextStyle(fontSize: 12),
            ),
            value: manager.followSystemDark,
            onChanged: manager.setFollowSystemDark,
          ),
        ],
      ),
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.theme,
    required this.selected,
    required this.onTap,
  });
  final PigeonTheme theme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxHeight: 132,
                minWidth: double.infinity,
              ),
              child: AspectRatio(
                aspectRatio: .94,
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(borderRadius: radius),
                  foregroundDecoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: selected
                          ? PigeonPalette.gold
                          : Theme.of(context).colorScheme.outlineVariant,
                      width: selected ? 3 : .7,
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      PigeonSky(preview: theme),
                      const FractionallySizedBox(
                        widthFactor: .85,
                        heightFactor: .85,
                        alignment: Alignment.bottomCenter,
                        child: Image(
                          image: ResizeImage(
                            AssetImage('assets/pigeon/bird.webp'),
                            width: 360,
                          ),
                          fit: BoxFit.contain,
                          excludeFromSemantics: true,
                        ),
                      ),
                      if (selected)
                        const Positioned(
                          top: 7,
                          right: 7,
                          child: PigeonCheck(size: 22),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              theme.label,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppIconCard extends StatefulWidget {
  const _AppIconCard();

  @override
  State<_AppIconCard> createState() => _AppIconCardState();
}

class _AppIconCardState extends State<_AppIconCard> {
  AppIconChoice? _current;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final storage = context.read<StorageService>();
    AppIconChoice current;
    try {
      current = AppIconChoice.fromId(await storage.loadAppIcon());
    } catch (_) {
      current = AppIconChoice.pigeon;
    }
    String? error;
    try {
      final actual = await OhosAppIconService.instance.getCurrent();
      current = actual;
      await _savePreference(storage, actual.id);
    } catch (e) {
      error = OhosAppIconService.describeError(e);
    }
    if (!mounted) return;
    setState(() {
      _current = current;
      _loading = false;
      _error = error;
    });
  }

  Future<void> _savePreference(StorageService storage, String id) async {
    try {
      await storage.saveAppIcon(id);
    } catch (_) {
      // 系统侧已持久化图标状态，本地偏好仅作读取失败时的兜底
    }
  }

  Future<void> _select(AppIconChoice choice) async {
    if (_busy || _loading || _current == choice) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final storage = context.read<StorageService>();
    try {
      await OhosAppIconService.instance.setIcon(choice);
      await _savePreference(storage, choice.id);
      if (!mounted) return;
      setState(() {
        _current = choice;
        _busy = false;
      });
      NotificationHelper.showSuccess(
        context,
        '已切换为${choice.label}，若桌面图标未变化请重启应用或返回桌面查看',
      );
    } catch (e) {
      final message = OhosAppIconService.describeError(e);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = message;
      });
      NotificationHelper.showError(context, '切换图标失败', detail: message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      fontSize: 11,
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Icon(
                  Icons.apps_outlined,
                  size: 20,
                  color: theme.colorScheme.onSurface,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '应用图标',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text('切换桌面显示的应用图标', style: hintStyle),
                    ],
                  ),
                ),
                if (_loading || _busy)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                for (var i = 0; i < AppIconChoice.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _AppIconChoiceTile(
                      choice: AppIconChoice.values[i],
                      selected: _current == AppIconChoice.values[i],
                      onTap: (_busy || _loading)
                          ? null
                          : () => _select(AppIconChoice.values[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.info_outline,
                  size: 14,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    '切换后桌面图标立即变更；若系统未刷新，请重启应用或返回桌面查看。',
                    style: hintStyle,
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 14,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _error!,
                      key: const ValueKey('app-icon-error'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontSize: 11,
                        color: theme.colorScheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _AppIconChoiceTile extends StatelessWidget {
  const _AppIconChoiceTile({
    required this.choice,
    required this.selected,
    required this.onTap,
  });

  final AppIconChoice choice;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final radius = BorderRadius.circular(12);
    return Semantics(
      selected: selected,
      button: true,
      inMutuallyExclusiveGroup: true,
      label: '${choice.label} ${choice.subtitle}',
      child: InkWell(
        key: ValueKey('app-icon-choice-${choice.id}'),
        borderRadius: radius,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Row(
            children: [
              Container(
                key: ValueKey('app-icon-preview-${choice.id}'),
                width: 44,
                height: 44,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  borderRadius: radius,
                  color: theme.colorScheme.surfaceContainerHighest,
                ),
                foregroundDecoration: BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(
                    color: selected
                        ? PigeonPalette.gold
                        : theme.colorScheme.outlineVariant,
                    width: selected ? 2.5 : .7,
                  ),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.asset(
                      choice.previewAsset,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => Icon(
                        choice == AppIconChoice.legacy
                            ? Icons.text_fields
                            : Icons.flutter_dash,
                        size: 24,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (selected)
                      const Positioned(
                        top: 2,
                        right: 2,
                        child: PigeonCheck(size: 16),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      choice.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      choice.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.2,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebDebugToggleTile extends StatefulWidget {
  const _WebDebugToggleTile();

  @override
  State<_WebDebugToggleTile> createState() => _WebDebugToggleTileState();
}

class _WebDebugToggleTileState extends State<_WebDebugToggleTile> {
  bool _allowLan = false;
  List<String> _serviceUrls = [];

  @override
  void initState() {
    super.initState();
    final service = WebDebugService.instance;
    _allowLan = service.isRunning && service.allowLan;
    _serviceUrls = List.of(service.hostUrls);
  }

  Future<void> _toggle(bool value) async {
    if (value) {
      if (kIsWeb) {
        NotificationHelper.showError(context, '当前为 Web 构建，无法启动本地调试服务');
        return;
      }
      try {
        // 默认只监听 127.0.0.1；局域网访问需要用户单独确认后开启。
        final ok = await WebDebugService.instance.start(allowLan: _allowLan);
        if (!mounted) return;
        _serviceUrls = WebDebugService.instance.hostUrls;
        setState(() {});
        AppLog.action(
          ok
              ? 'Web 调试服务启动: ${_serviceUrls.join(", ")}'
                    '${_allowLan ? "（局域网）" : "（仅本机）"}'
              : 'Web 调试服务启动失败',
        );
        if (ok) {
          NotificationHelper.showSuccess(context, 'Web 调试服务已启动');
        } else {
          NotificationHelper.showError(context, 'Web 调试服务启动失败');
        }
      } catch (e) {
        NotificationHelper.showError(context, '启动失败：$e');
      }
    } else {
      await WebDebugService.instance.stop();
      if (!mounted) return;
      _serviceUrls = [];
      // 关闭服务后恢复默认仅本机，再次启用需重新确认局域网访问。
      setState(() {
        _allowLan = false;
      });
      AppLog.action('Web 调试服务已停止');
      NotificationHelper.showError(context, 'Web 调试服务已停止');
    }
  }

  Future<void> _toggleLan(bool value) async {
    if (value) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('允许局域网访问？'),
          content: const Text(
            '开启后，同一网络内的其它设备只要拿到访问令牌，就能读取本机日志'
            '并调用站点调试接口。请只在可信网络下临时开启，用完及时关闭。',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('允许局域网访问'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;

    setState(() {
      _allowLan = value;
    });

    if (!WebDebugService.instance.isRunning) return;
    await WebDebugService.instance.stop();
    final ok = await WebDebugService.instance.start(allowLan: value);
    if (!mounted) return;
    _serviceUrls = WebDebugService.instance.hostUrls;
    setState(() {
      if (!ok) _allowLan = false;
    });
    AppLog.action(
      ok ? 'Web 调试服务切换为${value ? "局域网" : "仅本机"}监听' : 'Web 调试服务重启失败',
    );
    if (!ok) {
      NotificationHelper.showError(context, '切换监听范围失败');
    }
  }

  @override
  Widget build(BuildContext context) {
    final running = WebDebugService.instance.isRunning;
    final allowLan = running ? WebDebugService.instance.allowLan : _allowLan;
    return SwitchListTile(
      secondary: const Icon(Icons.bug_report),
      title: const Text('Web 调试'),
      subtitle: running
          ? Builder(
              builder: (context) {
                final urls = _serviceUrls.isNotEmpty
                    ? _serviceUrls
                    : WebDebugService.instance.hostUrls;
                final token = WebDebugService.instance.accessToken;
                final base = urls.isNotEmpty ? urls.first : '';
                final accessUrls = WebDebugService.instance.accessUrls;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('运行中，点击复制带令牌的地址：'),
                    const SizedBox(height: 4),
                    ...accessUrls.map(
                      (url) => InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: url));
                          NotificationHelper.showSuccess(context, '已复制到剪贴板');
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            url,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.primary,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '访问令牌：$token',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      '日志面板：${base}logs#token=$token',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      'AI 读取：${base}api/logs/raw（请求头 X-Debug-Token）',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            allowLan ? '局域网可访问（需令牌）' : '仅本机可访问（127.0.0.1）',
                            style: TextStyle(
                              fontSize: 12,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                        Switch(value: allowLan, onChanged: _toggleLan),
                      ],
                    ),
                  ],
                );
              },
            )
          : const Text('启用后仅本机可访问；需要时可再单独开启局域网访问'),
      value: running,
      onChanged: _toggle,
    );
  }
}

class _AutoLoadImagesTile extends StatefulWidget {
  @override
  State<_AutoLoadImagesTile> createState() => _AutoLoadImagesTileState();
}

class _AutoLoadImagesTileState extends State<_AutoLoadImagesTile> {
  bool _autoLoad = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSetting();
  }

  Future<void> _loadSetting() async {
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final autoLoad = await storage.loadAutoLoadImages();
      if (mounted) {
        setState(() {
          _autoLoad = autoLoad;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _saveSetting(bool value) async {
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      await storage.saveAutoLoadImages(value);
      if (mounted) {
        setState(() => _autoLoad = value);
      }
    } catch (e) {
      // 保存失败时恢复原值
      if (mounted) {
        setState(() => _autoLoad = !value);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const ListTile(
        leading: Icon(Icons.image_outlined),
        title: Text('自动加载图片'),
        trailing: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return SwitchListTile(
      secondary: const Icon(Icons.image_outlined),
      title: const Text('详情页图片'),
      value: _autoLoad,
      onChanged: _saveSetting,
    );
  }
}

class _AutoAddSiteTagTile extends StatefulWidget {
  const _AutoAddSiteTagTile();

  @override
  State<_AutoAddSiteTagTile> createState() => _AutoAddSiteTagTileState();
}

class _AutoAddSiteTagTileState extends State<_AutoAddSiteTagTile> {
  bool _enabled = false;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSetting();
  }

  Future<void> _loadSetting() async {
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final enabled = await storage.loadAutoAddSiteTag();
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '加载自动站点标签设置失败：$e');
      }
    }
  }

  Future<void> _saveSetting(bool enabled) async {
    setState(() => _saving = true);
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      await storage.saveAutoAddSiteTag(enabled);
      if (mounted) {
        setState(() => _enabled = enabled);
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '保存自动站点标签设置失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.sell_outlined),
      title: const Text('自动添加站点标签'),
      value: _enabled,
      onChanged: _loading || _saving ? null : _saveSetting,
    );
  }
}

/// 下载管理任务列表是否只展示活跃任务（下载中、做种中、暂停中）。
/// 与旧下载页筛选栏的「仅显示活跃」开关共用同一项持久化设置，
/// 存储里保存的是相反语义的 showAll（默认 false，即仅显示活跃）。
class _ActiveOnlyDownloadTile extends StatefulWidget {
  const _ActiveOnlyDownloadTile();

  @override
  State<_ActiveOnlyDownloadTile> createState() =>
      _ActiveOnlyDownloadTileState();
}

class _ActiveOnlyDownloadTileState extends State<_ActiveOnlyDownloadTile> {
  bool _activeOnly = true;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _loadSetting();
  }

  Future<void> _loadSetting() async {
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      final showAll = await storage.loadDownloadTasksShowAll();
      if (mounted) {
        setState(() {
          _activeOnly = !showAll;
          _loading = false;
        });
      }
    } catch (_) {
      // 读取失败时保持默认开启，不打断设置页其它项的加载
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _saveSetting(bool activeOnly) async {
    setState(() => _saving = true);
    try {
      final storage = Provider.of<StorageService>(context, listen: false);
      await storage.saveDownloadTasksShowAll(!activeOnly);
      if (mounted) {
        setState(() => _activeOnly = activeOnly);
      }
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '保存仅显示活跃设置失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      secondary: const Icon(Icons.filter_alt_outlined),
      title: const Text('仅显示活跃'),
      subtitle: const Text('下载管理只展示下载中、做种中和暂停中的任务'),
      value: _activeOnly,
      onChanged: _loading || _saving ? null : _saveSetting,
    );
  }
}

class _TorrentSwipeModeTile extends StatefulWidget {
  const _TorrentSwipeModeTile();

  @override
  State<_TorrentSwipeModeTile> createState() => _TorrentSwipeModeTileState();
}

class _TorrentSwipeModeTileState extends State<_TorrentSwipeModeTile> {
  bool _saving = false;

  String _label(TorrentSwipeMode mode) => switch (mode) {
    TorrentSwipeMode.revealButtons => '左滑显示按钮',
    TorrentSwipeMode.swipeActions => '左滑收藏，右滑下载',
  };

  Future<void> _selectMode(DisplaySettingsManager settings) async {
    final selected = await showDialog<TorrentSwipeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('种子滑动操作'),
        children: TorrentSwipeMode.values
            .map(
              (mode) => SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(mode),
                child: Row(
                  children: [
                    Icon(
                      settings.torrentSwipeMode == mode
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_label(mode))),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (!mounted || selected == null || selected == settings.torrentSwipeMode) {
      return;
    }
    setState(() => _saving = true);
    try {
      await settings.setTorrentSwipeMode(selected);
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '保存种子列表滑动方式失败: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<DisplaySettingsManager>();
    return ListTile(
      leading: const Icon(Icons.swipe),
      title: const Text('种子滑动操作'),
      subtitle: Text(_label(settings.torrentSwipeMode)),
      trailing: _saving || settings.isLoading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _saving || settings.isLoading ? null : () => _selectMode(settings),
    );
  }
}

class _DetailActionsModeTile extends StatefulWidget {
  const _DetailActionsModeTile();

  @override
  State<_DetailActionsModeTile> createState() => _DetailActionsModeTileState();
}

class _DetailActionsModeTileState extends State<_DetailActionsModeTile> {
  bool _saving = false;

  String _label(DetailActionsMode mode) => switch (mode) {
    DetailActionsMode.floating => '悬浮按钮（右下角）',
    DetailActionsMode.inline => '内嵌按钮（旧版）',
  };

  Future<void> _selectMode(DisplaySettingsManager settings) async {
    final selected = await showDialog<DetailActionsMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('详情页操作按钮'),
        children: DetailActionsMode.values
            .map(
              (mode) => SimpleDialogOption(
                onPressed: () => Navigator.of(context).pop(mode),
                child: Row(
                  children: [
                    Icon(
                      settings.detailActionsMode == mode
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(_label(mode))),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
    if (!mounted ||
        selected == null ||
        selected == settings.detailActionsMode) {
      return;
    }
    setState(() => _saving = true);
    try {
      await settings.setDetailActionsMode(selected);
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '保存详情页操作按钮模式失败: $e');
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<DisplaySettingsManager>();
    return ListTile(
      leading: const Icon(Icons.touch_app_outlined),
      title: const Text('详情页操作按钮'),
      subtitle: Text(_label(settings.detailActionsMode)),
      trailing: _saving || settings.isLoading
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: _saving || settings.isLoading ? null : () => _selectMode(settings),
    );
  }
}

class _ShowCoverImagesTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Consumer<DisplaySettingsManager>(
      builder: (context, displaySettings, child) {
        if (displaySettings.isLoading) {
          return child!;
        }

        final showCover = displaySettings.showCoverImages;
        return SwitchListTile(
          secondary: const Icon(Icons.photo_library_outlined),
          title: const Text('封面图片'),
          value: showCover,
          onChanged: (value) async {
            try {
              await displaySettings.setShowCoverImages(value);
            } catch (e) {
              if (context.mounted) {
                NotificationHelper.showError(context, '保存封面图片设置失败: $e');
              }
            }
          },
        );
      },
      child: const ListTile(
        leading: Icon(Icons.photo_library_outlined),
        title: Text('封面图片'),
        trailing: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      ),
    );
  }
}

class _DisplayTagSettingsTile extends StatefulWidget {
  const _DisplayTagSettingsTile();

  @override
  State<_DisplayTagSettingsTile> createState() =>
      _DisplayTagSettingsTileState();
}

class _DisplayTagSettingsTileState extends State<_DisplayTagSettingsTile> {
  bool _expanded = false;
  bool _saving = false;

  Future<void> _toggleTag(String tagName) async {
    final settings = context.read<DisplaySettingsManager>();
    final visibleTags = Set<String>.of(settings.visibleTags);
    if (!visibleTags.remove(tagName)) {
      visibleTags.add(tagName);
    }
    setState(() {
      _saving = true;
    });
    try {
      await settings.setVisibleTags(visibleTags);
    } catch (e) {
      if (mounted) {
        NotificationHelper.showError(context, '保存标签展示设置失败：$e');
      }
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<DisplaySettingsManager>();
    return ExpansionTile(
      leading: const Icon(Icons.label_outline),
      title: const Text('过滤标签'),
      initiallyExpanded: _expanded,
      onExpansionChanged: (value) {
        setState(() {
          _expanded = value;
        });
      },
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: TagType.values.map((tag) {
              final isSelected = settings.visibleTags.contains(tag.name);
              return FilterChip(
                label: Text(tag.content),
                selected: isSelected,
                onSelected: settings.isLoading || _saving
                    ? null
                    : (bool selected) {
                        _toggleTag(tag.name);
                      },
                backgroundColor: tag.color.withValues(alpha: 0.1),
                selectedColor: tag.color.withValues(alpha: 0.3),
                labelStyle: TextStyle(
                  color: isSelected
                      ? tag.color
                      : Theme.of(context).textTheme.bodyMedium?.color,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                ),
                checkmarkColor: tag.color,
                side: BorderSide(
                  color: isSelected
                      ? tag.color
                      : Colors.grey.withValues(alpha: 0.3),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _LogToFileTile extends StatefulWidget {
  const _LogToFileTile();

  @override
  State<_LogToFileTile> createState() => _LogToFileTileState();
}

class _LogToFileTileState extends State<_LogToFileTile> {
  bool _enabled = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final enabled = await StorageService.instance.loadLogToFileEnabled();
      if (mounted) {
        setState(() {
          _enabled = enabled;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _set(bool value) async {
    try {
      await StorageService.instance.saveLogToFileEnabled(value);
      await LogFileService.instance.setEnabled(value);
      if (!mounted) return;
      setState(() => _enabled = value);
      AppLog.action(value ? '开启本地日志记录' : '关闭本地日志记录');

      NotificationHelper.showInfo(context, value ? '已开启本地日志记录' : '已关闭本地日志记录');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '操作失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const ListTile(
        leading: Icon(Icons.bug_report),
        title: Text('记录日志到本地文件'),
        trailing: SizedBox(
          width: 20,
          height: 20,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    }

    return SwitchListTile(
      secondary: const Icon(Icons.bug_report),
      title: const Text('记录日志到本地文件'),
      subtitle: const Text('用于问题定位与反馈（Web 不支持）'),
      value: _enabled,
      onChanged: kIsWeb ? null : _set,
    );
  }
}

class _ExportLogsTile extends StatelessWidget {
  const _ExportLogsTile();

  Future<void> _shareLatest(BuildContext context) async {
    try {
      if (kIsWeb) {
        NotificationHelper.showError(context, 'Web 平台不支持文件落盘');
        return;
      }

      final snapshot = await LogFileService.instance.createShareSnapshot();
      if (!context.mounted) return;
      if (snapshot == null) {
        NotificationHelper.showError(context, '暂无可分享日志内容或未开启记录');
        return;
      }

      // 优先走系统分享面板；鸿蒙（ohos）没有 share_plus 原生实现，调用会抛
      // MissingPluginException，此时回退到「另存为文件」，用 file_picker 保存。
      try {
        await SharePlus.instance.share(
          ShareParams(files: [XFile(snapshot.path)], text: 'PT-Mate 日志'),
        );
        return;
      } catch (_) {
        // 忽略分享失败，回退到保存
      }

      final bytes = await XFile(snapshot.path).readAsBytes();
      final saved = await FilePicker.saveFile(
        dialogTitle: '导出日志文件',
        fileName: snapshot.uri.pathSegments.last,
        bytes: bytes,
      );
      if (!context.mounted) return;
      if (saved == null) {
        NotificationHelper.showInfo(context, '已取消导出日志');
      } else {
        NotificationHelper.showInfo(context, '日志已导出');
      }
    } catch (e) {
      if (!context.mounted) return;
      NotificationHelper.showError(context, '导出日志失败: $e');
    } finally {
      // 导出后清理旧快照，避免临时目录长期堆积日志副本。
      try {
        await LogFileService.instance.cleanupShareSnapshots();
      } catch (_) {}
    }
  }

  Future<void> _openDir(BuildContext context) async {
    try {
      if (kIsWeb) {
        NotificationHelper.showError(context, 'Web 平台不支持文件落盘');
        return;
      }
      final dir = await LogFileService.instance.logsDirectoryPath();
      if (!context.mounted) return;
      NotificationHelper.showInfo(context, '日志目录: $dir（应用私有目录，部分文件管理器不可见）');
    } catch (e) {
      NotificationHelper.showError(context, '打开目录失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.share),
      title: const Text('导出日志'),
      subtitle: const Text('通过系统分享面板发送日志给开发者'),
      onTap: () async {
        await showModalBottomSheet<void>(
          context: context,
          builder: (ctx) {
            return SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ListTile(
                    leading: const Icon(Icons.ios_share),
                    title: const Text('分享最新日志文件'),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _shareLatest(context);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.folder_open),
                    title: const Text('显示日志目录路径'),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await _openDir(context);
                    },
                  ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          style: TextButton.styleFrom(
                            side: BorderSide(
                              color: Theme.of(ctx).colorScheme.outline,
                              width: 1.0,
                            ),
                          ),
                          child: const Text('取消'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _ClearLogsTile extends StatelessWidget {
  const _ClearLogsTile();

  Future<void> _clear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('清理日志'),
        content: const Text('确定要删除所有日志文件吗？此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            style: TextButton.styleFrom(
              side: BorderSide(
                color: Theme.of(ctx).colorScheme.outline,
                width: 1.0,
              ),
            ),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      final count = await LogFileService.instance.clearLogs();
      AppLog.action('清理日志文件 $count 个');
      if (!context.mounted) return;
      NotificationHelper.showSuccess(context, '已清理日志文件 $count 个');
    } catch (e) {
      if (!context.mounted) return;
      NotificationHelper.showError(context, '清理失败: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: const Icon(Icons.delete_forever),
      title: const Text('清理日志'),
      subtitle: const Text('删除应用日志目录下的所有日志文件'),
      onTap: () => _clear(context),
    );
  }
}
