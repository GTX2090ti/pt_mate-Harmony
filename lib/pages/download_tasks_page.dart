import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:dio/dio.dart';

import '../services/storage/storage_service.dart';
import '../services/downloader/downloader_capabilities.dart';
import '../services/downloader/downloader_config.dart';
import '../services/downloader/downloader_service.dart';
import '../services/downloader/downloader_models.dart';
import '../services/downloader/seed_health_monitor.dart';
import '../services/downloader/disk_guard_service.dart';
import '../utils/format.dart';

import '../widgets/responsive_layout.dart';
import '../widgets/pigeon.dart';
import '../widgets/pigeon_dropdown.dart';
import '../widgets/pigeon_notice.dart';
import '../widgets/pigeon_search_field.dart';
import '../utils/downloader_utils.dart';
import '../services/theme/app_tokens.dart';
import 'downloader_settings_page.dart';

import 'package:pt_mate/utils/notification_helper.dart';

import 'tracker_manager_page.dart';
import 'download_health_page.dart';
import 'qb_settings_page.dart';
import '../widgets/category_picker_dialog.dart';
import '../widgets/tag_picker_dialog.dart';
import '../utils/screen_utils.dart';

enum SortField {
  name,
  dlSpeed,
  upSpeed,
  addedOn,
  completionOn,
  ratio,
  size,
  progress,
}

/// qBittorrent 用于表示"无限"ETA 的值（100天，单位：秒）
const int kInfinityEtaInSeconds = 8640000;

extension SortFieldLabel on SortField {
  String get label => switch (this) {
    SortField.name => '名称',
    SortField.dlSpeed => '下载速度',
    SortField.upSpeed => '上传速度',
    SortField.addedOn => '添加时间',
    SortField.completionOn => '完成时间',
    SortField.ratio => '分享率',
    SortField.size => '大小',
    SortField.progress => '进度',
  };
}

class DownloadTasksPage extends StatefulWidget {
  const DownloadTasksPage({super.key, this.initialTasks});

  /// 仅供测试注入初始任务列表，正式运行始终由下载器加载。
  @visibleForTesting
  final List<DownloadTask>? initialTasks;

  @override
  State<DownloadTasksPage> createState() => _DownloadTasksPageState();
}

/// 任务状态筛选
enum TaskFilter {
  all('全部'),
  downloading('下载中'),
  uploading('做种中'),
  paused('已暂停'),
  completed('已完成');

  const TaskFilter(this.label);
  final String label;
}

/// 按状态 Tab、兼容开关、分类、标签、搜索词筛出当前可见的任务
///
/// 列表渲染与「全选」作用域共用这一份实现：两份过滤逻辑各自演进过一次，
/// 结果全选作用到了看不见的任务上，所以这里必须是唯一入口。
List<DownloadTask> filterVisibleTasks({
  required List<DownloadTask> tasks,
  required TaskFilter statusFilter,
  required bool showAllTasks,
  required Set<String> categoryFilter,
  required Set<String> tagFilter,
  required String searchQuery,
}) {
  var filtered = tasks.where((task) {
    switch (statusFilter) {
      case TaskFilter.all:
        return true;
      case TaskFilter.downloading:
        return DownloadTaskState.isDownloading(task.state) ||
            task.state == DownloadTaskState.queuedDL ||
            task.state == DownloadTaskState.checkingDL ||
            task.state == DownloadTaskState.allocating ||
            task.state == DownloadTaskState.checkingResumeData ||
            task.state == DownloadTaskState.moving;
      case TaskFilter.uploading:
        return task.state == DownloadTaskState.uploading ||
            task.state == DownloadTaskState.forcedUP ||
            task.state == DownloadTaskState.stalledUP ||
            task.state == DownloadTaskState.queuedUP ||
            task.state == DownloadTaskState.checkingUP;
      case TaskFilter.paused:
        return DownloadTaskState.isPaused(task.state) ||
            task.state == DownloadTaskState.stoppedDL;
      case TaskFilter.completed:
        return task.progress >= 1.0 &&
            (task.state == DownloadTaskState.uploading ||
                task.state == DownloadTaskState.forcedUP ||
                task.state == DownloadTaskState.stalledUP ||
                task.state == DownloadTaskState.queuedUP ||
                task.state == DownloadTaskState.checkingUP ||
                task.state == DownloadTaskState.pausedUP);
    }
  }).toList();

  // 兼容旧开关：showAll 为 false 时仅显示活跃状态
  if (!showAllTasks && statusFilter == TaskFilter.all) {
    filtered = filtered
        .where(
          (task) =>
              task.state == DownloadTaskState.downloading ||
              task.state == DownloadTaskState.uploading ||
              task.state == DownloadTaskState.pausedDL ||
              task.state == DownloadTaskState.stalledDL ||
              task.state == DownloadTaskState.stoppedDL,
        )
        .toList();
  }

  // 筛选面板：仅展示单选中的分类（空集表示「全部」）
  if (categoryFilter.isNotEmpty) {
    filtered = filtered
        .where((task) => categoryFilter.contains(task.category.trim()))
        .toList();
  }

  // 标签维度：命中所选任一标签即保留
  if (tagFilter.isNotEmpty) {
    filtered = filtered
        .where((task) => task.tags.any((tag) => tagFilter.contains(tag.trim())))
        .toList();
  }

  // 搜索关键词
  if (searchQuery.isNotEmpty) {
    filtered = filtered
        .where(
          (task) => task.name.toLowerCase().contains(searchQuery.toLowerCase()),
        )
        .toList();
  }

  return filtered;
}

class _DownloadTasksPageState extends State<DownloadTasksPage> {
  Timer? _refreshTimer;
  StreamSubscription<String>? _configChangeSubscription;
  Future<void>? _inFlightTaskLoad;

  // 状态变量
  bool _isLoading = true;
  String? _errorMessage;
  List<DownloadTask> _tasks = [];
  TransferInfo? _transferInfo;
  ServerState? _serverState;
  DownloaderConfig? _downloaderConfig;
  String? _password;
  bool _showAllTasks = false; // 控制是否显示全部任务
  // ===== 专业增强状态 =====
  bool _selectionMode = false; // 批量选择模式
  final Set<String> _selectedHashes = {}; // 选中的任务哈希
  DiskGuardConfig? _diskGuardConfig; // 磁盘守卫配置
  List<DownloadTask> _readyToDelete = []; // 已达可删种标准的任务
  String _searchQuery = ''; // 搜索关键词
  final TextEditingController _searchController = TextEditingController();

  // 排序状态
  SortField _sortField = SortField.addedOn;
  bool _sortAscending = false;

  // 过滤 + 排序结果缓存。列表在滚动时每帧都会重建，而任务数据与筛选条件
  // 通常几十秒才变一次；签名命中时直接复用，避免每帧重排上千条任务。
  List<DownloadTask>? _cachedView;
  String? _cachedViewKey;

  // 状态筛选 Tab（qB 风格）
  TaskFilter _statusFilter = TaskFilter.all;

  // 筛选面板：单选中的分类，空集表示「全部」
  final Set<String> _categoryFilter = {};

  // 筛选面板：多选中的标签（命中任一即显示），空集表示不限
  final Set<String> _tagFilter = {};

  @override
  void initState() {
    super.initState();
    if (widget.initialTasks != null) {
      _tasks = List.of(widget.initialTasks!);
      _isLoading = false;
    }
    StorageService.instance.loadDownloadTasksShowAll().then((value) {
      if (mounted) {
        setState(() {
          _showAllTasks = value;
        });
      }
    });
    StorageService.instance.loadDownloadTasksCategoryFilter().then((value) {
      if (mounted) setState(() => _categoryFilter.addAll(value));
    });
    StorageService.instance.loadDownloadTasksTagFilter().then((value) {
      if (mounted) setState(() => _tagFilter.addAll(value));
    });
    _loadDownloaderConfig();
    _startAutoRefresh();

    // 监听配置变更
    _configChangeSubscription = DownloaderService.instance.configChangeStream
        .listen((configId) {
          // 当配置发生变更时，重置 client 并重新加载配置
          _resetClient();
          _loadDownloaderConfig();
        });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _configChangeSubscription?.cancel();
    _searchController.dispose();
    _resetClient(); // 清理 client 实例
    super.dispose();
  }

  // 启动自动刷新（间隔从设置读取）
  void _startAutoRefresh() {
    _refreshTimer?.cancel();
    StorageService.instance.loadDownloadTasksRefreshInterval().then((seconds) {
      if (!mounted) return;
      _refreshTimer = Timer.periodic(Duration(seconds: seconds), (timer) {
        if (_downloaderConfig != null && _password != null && mounted) {
          _loadTasks(silent: true); // 使用静默模式
        }
      });
    });
  }

  // 加载下载器配置
  Future<void> _loadDownloaderConfig() async {
    try {
      final defId = await StorageService.instance.loadDefaultDownloaderId();
      if (defId == null) {
        setState(() {
          _isLoading = false;
          _downloaderConfig = null;
          _password = null;
          _errorMessage = '未配置下载器';
        });
        return;
      }

      final configs = await StorageService.instance.loadDownloaderConfigs();
      final configMap = configs.firstWhere(
        (e) => e['id'] == defId,
        orElse: () =>
            configs.isNotEmpty ? configs.first : throw Exception('未找到默认下载器'),
      );

      final config = DownloaderConfig.fromJson(configMap);
      final password = await StorageService.instance.loadDownloaderPassword(
        config.id,
      );
      if ((password ?? '').isEmpty) {
        setState(() {
          _isLoading = false;
          _downloaderConfig = config;
          _password = null;
          _errorMessage = '未保存密码';
        });
        return;
      }

      setState(() {
        _downloaderConfig = config;
        _password = password;
      });

      // 配置更改时重置 client
      _resetClient();

      await _loadTasks();
    } catch (e) {
      setState(() {
        _isLoading = false;
        _downloaderConfig = null;
        _password = null;
        _errorMessage = '加载配置失败: $e';
      });
    }
  }

  /// Deluge / ruTorrent 只有 label，没有与分类并列的标签体系，相关入口整段隐藏
  bool get _supportsTags => _downloaderConfig?.type.supportsTags ?? false;

  /// 自动种子管理只有 qB 与 Deluge 实现得了，其余下载器没有这个开关
  bool get _supportsAutoManagement =>
      _downloaderConfig != null &&
      DownloaderCapabilities.forType(_downloaderConfig!.type)
          .has(DownloaderFeature.autoManagement);

  // 获取或创建 client 实例
  dynamic _getClient() {
    if (_downloaderConfig == null || _password == null) {
      return null;
    }

    // 使用 DownloaderService 的缓存机制（包含配置更新回调）
    return DownloaderService.instance.getClient(
      config: _downloaderConfig!,
      password: _password!,
    );
  }

  /// 重置客户端
  void _resetClient() {
    // 清除 DownloaderService 中的缓存
    if (_downloaderConfig != null) {
      DownloaderService.instance.clearConfigCache(_downloaderConfig!.id);
    }
  }

  // 加载下载任务（同一时刻只允许一个请求在途，避免轮询与手动刷新并发）
  Future<void> _loadTasks({bool silent = false}) {
    final inFlight = _inFlightTaskLoad;
    if (inFlight != null) return inFlight;

    late final Future<void> tracked;
    final future = _loadTasksInternal(silent: silent);
    tracked = future.whenComplete(() {
      if (identical(_inFlightTaskLoad, tracked)) {
        _inFlightTaskLoad = null;
      }
    });
    _inFlightTaskLoad = tracked;
    return tracked;
  }

  Future<void> _loadTasksInternal({required bool silent}) async {
    // 「仅显示活跃」开关已移到主设置页，每次刷新时同步一次，
    // 避免从设置页改完返回后页面仍按旧值筛选。
    final showAll = await StorageService.instance.loadDownloadTasksShowAll();
    if (mounted && showAll != _showAllTasks) {
      setState(() {
        _showAllTasks = showAll;
      });
      _pruneSelectionToVisible();
    }
    if (_downloaderConfig == null || _password == null) return;

    if (!silent) {
      setState(() {
        _isLoading = true;
        _errorMessage = '';
      });
    }

    try {
      final client = _getClient();
      if (client == null) return;

      final List<dynamic> futures = await Future.wait([
        client.getTasks(),
        client.getTransferInfo(),
        client.getServerState(),
      ]);

      final diskConfig = await DiskGuardService.instance.loadConfig();
      final seedConfig = await SeedHealthMonitor.instance.loadConfig();
      final tasks = futures[0] as List<DownloadTask>;
      final ready = SeedHealthMonitor.findReadyToDelete(tasks, seedConfig);

      if (!mounted) return;
      setState(() {
        _tasks = tasks;
        _transferInfo = futures[1] as TransferInfo;
        _serverState = futures[2] as ServerState;
        _diskGuardConfig = diskConfig;
        _readyToDelete = ready;
        // 重新拉取后，已经不存在的任务要从选中集合里剔除，
        // 否则标题上的「已选 N 项」会一直虚高
        final alive = tasks.map((t) => t.hash).toSet();
        _selectedHashes.removeWhere((h) => !alive.contains(h));
        if (_selectionMode && _selectedHashes.isEmpty) {
          _selectionMode = false;
        }
        if (!silent) _isLoading = false;
        _errorMessage = null; // 清除错误信息
      });
    } catch (e) {
      // 静默模式下不更新错误状态，避免干扰用户
      if (!silent && mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = _friendlyTaskError(e);
        });
      }
    }
  }

  /// 把下载器连接异常转成可操作的中文提示
  String _friendlyTaskError(Object e) {
    if (e is DioException) {
      switch (e.type) {
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.sendTimeout:
        case DioExceptionType.receiveTimeout:
          return '连接下载器超时：请检查手机与下载器是否在同一网络（WiFi 下访问内网地址；流量下需公网地址/内网穿透）';
        case DioExceptionType.connectionError:
          return '无法连接下载器：请确认下载器在线、地址端口正确，且手机网络可访问该地址';
        default:
          break;
      }
    }
    return '加载任务失败: $e';
  }

  /// 多选态顶栏的紧凑图标按钮：更小图标 + 更紧间距，把宽度让给「已选 N 项」
  Widget _buildCompactAction({
    required IconData icon,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return IconButton(
      tooltip: tooltip,
      iconSize: 20,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
      icon: Icon(icon),
      onPressed: onPressed,
    );
  }

  @override
  Widget build(BuildContext context) {
    return ResponsiveLayout(
      currentRoute: '/download_tasks',
      appBar: PigeonHeader(
        title: _selectionMode ? '已选 ${_selectedHashes.length} 项' : '下载管理',
        leading: _selectionMode
            ? IconButton(
                tooltip: '退出批量选择',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() {
                    _selectionMode = false;
                    _selectedHashes.clear();
                  });
                },
              )
            : null,
        subtitle: _selectionMode
            ? null
            : TextButton(
                onPressed: _showDownloaderPicker,
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.onSurface,
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        _downloaderConfig?.name ?? '切换下载器',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(Icons.expand_more, size: 18),
                  ],
                ),
              ),
        actions: _selectionMode
            ? [
                _buildCompactAction(
                  icon: Icons.select_all,
                  tooltip: '全选',
                  onPressed: _selectAll,
                ),
                _buildCompactAction(
                  icon: Icons.pause,
                  tooltip: '批量暂停',
                  onPressed: _selectedHashes.isEmpty
                      ? null
                      : () => _bulkPause(),
                ),
                _buildCompactAction(
                  icon: Icons.play_arrow,
                  tooltip: '批量恢复',
                  onPressed: _selectedHashes.isEmpty
                      ? null
                      : () => _bulkResume(),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多批量操作',
                  enabled: _selectedHashes.isNotEmpty,
                  padding: EdgeInsets.zero,
                  iconSize: 20,
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    switch (value) {
                      case 'category':
                        _bulkSetCategory();
                      case 'tags':
                        _bulkAddTags();
                      case 'autoManagement':
                        _bulkSetAutoManagement();
                      case 'more':
                        _showPriorityMenu();
                      case 'delete':
                        _bulkDelete();
                    }
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem<String>(
                      value: 'category',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.folder_outlined),
                        title: Text('批量修改分类'),
                      ),
                    ),
                    if (_supportsTags)
                      const PopupMenuItem<String>(
                        value: 'tags',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.label_outline),
                          title: Text('批量添加标签'),
                        ),
                      ),
                    if (_supportsAutoManagement)
                      const PopupMenuItem<String>(
                        value: 'autoManagement',
                        child: ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(Icons.autorenew),
                          title: Text('批量自动种子管理'),
                        ),
                      ),
                    const PopupMenuItem<String>(
                      value: 'more',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.tune),
                        title: Text('更多操作…'),
                      ),
                    ),
                    const PopupMenuItem<String>(
                      value: 'delete',
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(Icons.delete_outline, color: Colors.red),
                        title: Text(
                          '删除选中任务',
                          style: TextStyle(color: Colors.red),
                        ),
                      ),
                    ),
                  ],
                ),
              ]
            : [_stats()],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Column(
              children: [
                _buildSearchAndFilterBar(),
                if (_errorMessage != null && _errorMessage!.isNotEmpty)
                  _taskNotice(),
                if (_serverState != null &&
                    _diskGuardConfig != null &&
                    DiskGuardService.instance.isWarning(
                      _serverState!.freeSpaceOnDisk,
                      _diskGuardConfig!,
                    ))
                  _buildDiskWarningBanner(),
                if (_readyToDelete.isNotEmpty && !_selectionMode)
                  _buildSeedHealthBanner(),
                Expanded(child: _buildAllTasksList()),
              ],
            ),
    );
  }

  Widget _taskNotice() {
    final configure = _downloaderConfig == null || _password == null;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: PigeonNotice(
          kind: configure ? NoticeKind.warning : NoticeKind.error,
          message: _errorMessage!,
          onDismiss: () => setState(() => _errorMessage = null),
          action: configure
              ? (
                  label: '去配置',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const DownloaderSettingsPage(),
                        settings: const RouteSettings(
                          name: '/downloader_settings',
                        ),
                      ),
                    );
                  },
                )
              : (label: '重试', onPressed: _loadDownloaderConfig),
        ),
      ),
    );
  }

  Widget _stats() {
    final info = _transferInfo;
    final server = _serverState;
    final wide = ScreenUtils.isLargeScreen(context);
    return TextButton(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => const DownloaderSettingsPage(),
          settings: const RouteSettings(name: '/downloader_settings'),
        ),
      ),
      style: TextButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurface,
        maximumSize: wide
            ? null
            : Size(MediaQuery.sizeOf(context).width * .43, 72),
        padding: wide ? null : const EdgeInsets.only(left: 4, right: 12),
      ),
      child: info == null || server == null
          ? const Text('下载器设置')
          : Tooltip(
              message:
                  '累计下载 ${Formatters.dataFromBytes(info.dlTotal)}  累计上传 ${Formatters.dataFromBytes(info.upTotal)}',
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '↑ ${Formatters.speedFromBytesPerSec(info.upSpeed)}  ↓ ${Formatters.speedFromBytesPerSec(info.dlSpeed)}\n剩余空间 ${Formatters.dataFromBytes(server.freeSpaceOnDisk)}',
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
    );
  }

  Future<void> _pauseTask(String hash) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.pauseTask(hash);

      if (!mounted) return;
      NotificationHelper.showInfo(context, '已暂停');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '暂停失败: $e');
    }
  }

  // 恢复任务
  Future<void> _resumeTask(String hash) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.resumeTask(hash);
      if (!mounted) return;
      NotificationHelper.showInfo(context, '已启动');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '恢复失败: $e');
    }
  }

  // 删除任务
  Future<void> _deleteTask(String hash, bool deleteFiles) async {
    if (_downloaderConfig == null || _password == null) return;

    try {
      final client = _getClient();
      if (client == null) return;

      await client.deleteTask(hash, deleteFiles: deleteFiles);

      if (!mounted) return;
      NotificationHelper.showInfo(context, deleteFiles ? '已删除任务和文件' : '已删除任务');
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '删除任务失败: $e');
    }
  }

  // ===== 批量操作 =====
  /// 批量模式下轻点或长按同一行都是勾选/取消；取消到空集就自动退出批量模式
  void _toggleTaskSelection(DownloadTask task) {
    HapticFeedback.lightImpact();
    setState(() {
      if (!_selectedHashes.remove(task.hash)) {
        _selectedHashes.add(task.hash);
      }
      if (_selectedHashes.isEmpty) _selectionMode = false;
    });
  }

  void _selectAll() {
    final visibleHashes = _buildFilteredTasks().map((t) => t.hash).toSet();
    setState(() {
      if (visibleHashes.isNotEmpty &&
          _selectedHashes.containsAll(visibleHashes)) {
        _selectedHashes.removeAll(visibleHashes);
      } else {
        _selectedHashes.addAll(visibleHashes);
      }
    });
  }

  /// 过滤条件签名：任一项变化都会让缓存失效。
  String _viewSignature() {
    String encode(Iterable<String> values) =>
        values.map((v) => '${v.length}:$v').join('|');
    final categories = _categoryFilter.toList()..sort();
    final tags = _tagFilter.toList()..sort();
    return '${identityHashCode(_tasks)}|$_statusFilter|$_showAllTasks|'
        '$_sortField|$_sortAscending|$_searchQuery|'
        '${encode(categories)}|${encode(tags)}';
  }

  /// 当前可见的任务，已按 [_sortField] 排序。
  ///
  /// 与 _buildAllTasksList 共用同一份过滤实现，并带签名缓存：滚动导致的
  /// 每帧重建不会重复过滤与排序。
  List<DownloadTask> _buildFilteredTasks() {
    final key = _viewSignature();
    final cached = _cachedView;
    if (cached != null && key == _cachedViewKey) return cached;

    final filtered = filterVisibleTasks(
      tasks: _tasks,
      statusFilter: _statusFilter,
      showAllTasks: _showAllTasks,
      categoryFilter: _categoryFilter,
      tagFilter: _tagFilter,
      searchQuery: _searchQuery,
    );

    filtered.sort((a, b) {
      final cmp = _compareTasks(a, b);
      return _sortAscending ? cmp : -cmp;
    });

    _cachedView = filtered;
    _cachedViewKey = key;
    return filtered;
  }

  int _compareTasks(DownloadTask a, DownloadTask b) {
    switch (_sortField) {
      case SortField.name:
        return a.name.compareTo(b.name);
      case SortField.dlSpeed:
        return a.dlspeed.compareTo(b.dlspeed);
      case SortField.upSpeed:
        return a.upspeed.compareTo(b.upspeed);
      case SortField.addedOn:
        return a.addedOn.compareTo(b.addedOn);
      case SortField.completionOn:
        return a.completionOn.compareTo(b.completionOn);
      case SortField.ratio:
        return a.ratio.compareTo(b.ratio);
      case SortField.size:
        return a.size.compareTo(b.size);
      case SortField.progress:
        return a.progress.compareTo(b.progress);
    }
  }

  /// 当筛选条件变化时，从选中集合里剔除已被筛掉的项
  void _pruneSelectionToVisible() {
    final visibleHashes = _buildFilteredTasks().map((t) => t.hash).toSet();
    setState(() {
      _selectedHashes.removeWhere((h) => !visibleHashes.contains(h));
      if (_selectionMode && _selectedHashes.isEmpty) {
        _selectionMode = false;
      }
    });
  }

  Future<void> _bulkPause() async {
    try {
      final client = _getClient();
      if (client == null) return;
      await client.pauseTasks(_selectedHashes.toList());
      if (!mounted) return;
      NotificationHelper.showInfo(context, '已暂停 ${_selectedHashes.length} 个任务');
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量暂停失败: $e');
    }
  }

  Future<void> _bulkResume() async {
    try {
      final client = _getClient();
      if (client == null) return;
      await client.resumeTasks(_selectedHashes.toList());
      if (!mounted) return;
      NotificationHelper.showInfo(context, '已恢复 ${_selectedHashes.length} 个任务');
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量恢复失败: $e');
    }
  }

  Future<void> _bulkDelete() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('批量删除'),
        content: const Text('是否同时删除文件？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('仅任务'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('同时删除文件'),
          ),
        ],
      ),
    );
    if (confirm == null) return;
    try {
      final client = _getClient();
      if (client == null) return;
      await client.deleteTasks(_selectedHashes.toList(), deleteFiles: confirm);
      if (!mounted) return;
      NotificationHelper.showInfo(context, '已删除 ${_selectedHashes.length} 个任务');
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量删除失败: $e');
    }
  }

  // 修改单个任务分类
  Future<void> _setTaskCategory(DownloadTask task) async {
    final config = _downloaderConfig;
    final pwd = _password;
    if (config == null || (pwd ?? '').isEmpty) {
      NotificationHelper.showError(context, '未配置下载器');
      return;
    }
    final category = await CategoryPickerDialog.show(
      context,
      config: config,
      password: pwd!,
      allowCreate: true,
    );
    if (category == null) return;
    try {
      await DownloaderService.instance.setCategory(
        config: config,
        password: pwd,
        hashes: [task.hash],
        category: category,
      );
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        category.isEmpty ? '已清除分类' : '已分类为：$category',
      );
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '修改分类失败: $e');
    }
  }

  // 批量修改分类
  Future<void> _bulkSetCategory() async {
    final config = _downloaderConfig;
    final pwd = _password;
    if (config == null || (pwd ?? '').isEmpty) {
      NotificationHelper.showError(context, '未配置下载器');
      return;
    }
    final category = await CategoryPickerDialog.show(
      context,
      config: config,
      password: pwd!,
      allowCreate: true,
    );
    if (category == null) return;
    if (!mounted) return;
    final count = _selectedHashes.length;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('批量修改分类'),
        content: Text(
          category.isEmpty
              ? '将清除 $count 个任务的分类，确认继续？'
              : '将把这 $count 个任务修改为分类"$category"，确认继续？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认修改'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await DownloaderService.instance.setCategory(
        config: config,
        password: pwd,
        hashes: _selectedHashes.toList(),
        category: category,
      );
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        '已为 ${_selectedHashes.length} 个任务设置分类：$category',
      );
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量修改分类失败: $e');
    }
  }

  // 批量添加标签
  Future<void> _bulkAddTags() async {
    final config = _downloaderConfig;
    final pwd = _password;
    if (config == null || (pwd ?? '').isEmpty) {
      NotificationHelper.showError(context, '未配置下载器');
      return;
    }
    final tags = await TagPickerDialog.show(
      context,
      config: config,
      password: pwd!,
    );
    if (tags == null || tags.isEmpty) return;
    try {
      final client = _getClient();
      if (client == null) return;
      await client.addTags(_selectedHashes.toList(), tags);
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        '已为 ${_selectedHashes.length} 个任务添加 ${tags.length} 个标签',
      );
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量添加标签失败: $e');
    }
  }

  /// 批量设置自动种子管理
  ///
  /// 开启后任务会跟随所属分类的保存路径，下载器可能真的把文件搬到那个目录，
  /// 所以这一步要用户明确选开启还是关闭，不做成「一键直接改」。
  Future<void> _bulkSetAutoManagement() async {
    final client = _getClient();
    if (client is! TorrentManagementClient ||
        !client.capabilities.has(DownloaderFeature.autoManagement)) {
      NotificationHelper.showError(context, '该下载器不支持自动种子管理');
      return;
    }
    final hashes = _selectedHashes.toList();
    if (hashes.isEmpty) return;

    final choice = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('批量自动种子管理'),
        content: Text(
          '共 ${hashes.length} 个任务。\n\n'
          '开启：任务跟随所属分类的保存路径，文件可能被移动到该分类的保存目录。\n'
          '关闭：任务停留在当前保存路径，不再跟随分类变化。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('关闭'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('开启'),
          ),
        ],
      ),
    );
    if (choice == null) return;

    try {
      await client.setAutoManagement(hashes, choice);
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        '已为 ${hashes.length} 个任务${choice ? '开启' : '关闭'}自动种子管理',
      );
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量设置自动种子管理失败: $e');
    }
  }

  /// qBittorrent 与 Deluge 都没有「把任务设成第 N 档优先级」的接口（4.6/5.0/master
  /// 都查过），队列只能相对移动或置顶/置底，所以这里走那四个真实存在的端点。
  Future<void> _queueAction(
    String label,
    Future<void> Function(TorrentManagementClient client, List<String> hashes)
    action,
  ) async {
    final client = _getClient();
    if (client is! TorrentManagementClient ||
        !client.capabilities.has(DownloaderFeature.queue)) {
      NotificationHelper.showError(context, '队列调整需要支持队列管理的下载器');
      return;
    }
    final hashes = _selectedHashes.toList();
    if (hashes.isEmpty) return;
    try {
      await action(client, hashes);
      if (!mounted) return;
      NotificationHelper.showInfo(context, '$label（${hashes.length} 个任务）');
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
      await _loadTasks(silent: true);
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '$label 失败: $e');
    }
  }

  void _showPriorityMenu() {
    showModalBottomSheet<int>(
      context: context,
      // 操作项较多，允许超过默认半屏高度并内部滚动，避免底部几项被裁掉
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheetContext).size.height * 0.85,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        '批量操作',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(sheetContext),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.arrow_upward),
                        title: const Text('队列上移'),
                        subtitle: const Text('在下载队列中前移一位'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _queueAction('队列上移', (c, h) => c.increasePriority(h));
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.arrow_downward),
                        title: const Text('队列下移'),
                        subtitle: const Text('在下载队列中后移一位'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _queueAction('队列下移', (c, h) => c.decreasePriority(h));
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.vertical_align_top),
                        title: const Text('队列置顶'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _queueAction('队列置顶', (c, h) => c.topPriority(h));
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.vertical_align_bottom),
                        title: const Text('队列置底'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _queueAction('队列置底', (c, h) => c.bottomPriority(h));
                        },
                      ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.folder_copy_outlined),
                        title: const Text('批量修改分类'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _bulkSetCategory();
                        },
                      ),
                      if (_supportsTags)
                        ListTile(
                          leading: const Icon(Icons.label_outline),
                          title: const Text('批量添加标签'),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _bulkAddTags();
                          },
                        ),
                      if (_supportsAutoManagement)
                        ListTile(
                          leading: const Icon(Icons.autorenew),
                          title: const Text('批量自动种子管理'),
                          subtitle: const Text('按分类保存路径跟随文件位置'),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _bulkSetAutoManagement();
                          },
                        ),
                      const Divider(height: 1),
                      ListTile(
                        leading: const Icon(Icons.replay),
                        title: const Text('批量重新校验'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _bulkRecheck();
                        },
                      ),
                      ListTile(
                        leading: const Icon(Icons.sync),
                        title: const Text('批量重新宣告'),
                        onTap: () {
                          Navigator.pop(sheetContext);
                          _bulkReannounce();
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _bulkRecheck() async {
    try {
      final client = _getClient();
      if (client == null) return;
      await client.recheckTorrents(_selectedHashes.toList());
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        '已发起 ${_selectedHashes.length} 个任务校验',
      );
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量校验失败: $e');
    }
  }

  Future<void> _bulkReannounce() async {
    try {
      final client = _getClient();
      if (client == null) return;
      await client.reannounceTorrents(_selectedHashes.toList());
      if (!mounted) return;
      NotificationHelper.showInfo(
        context,
        '已重新宣告 ${_selectedHashes.length} 个任务',
      );
      setState(() {
        _selectionMode = false;
        _selectedHashes.clear();
      });
    } catch (e) {
      if (!mounted) return;
      NotificationHelper.showError(context, '批量重新宣告失败: $e');
    }
  }

  // 构建搜索和过滤UI
  Widget _buildSearchAndFilterBar() {
    final wide = ScreenUtils.isLargeScreen(context);
    final actionStyle = MediaQuery.sizeOf(context).width < 360
        ? FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          )
        : null;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12),
      child: Column(
        children: [
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: PigeonSearchField(
                      controller: _searchController,
                      hint: '搜索任务',
                      onChanged: (v) {
                        setState(() => _searchQuery = v);
                        _pruneSelectionToVisible();
                      },
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              tooltip: '清除搜索',
                              icon: const Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                setState(() {
                                  _searchQuery = '';
                                });
                                _pruneSelectionToVisible();
                              },
                            ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                style: actionStyle,
                onPressed: () {
                  _loadTasks();
                  NotificationHelper.showInfo(context, '刷新任务列表');
                },
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('刷新'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          // 分类、标签、状态筛选和排序同处一行。窄屏按可用宽度等分并收紧
          // 内边距（极窄时让出前置图标），四个控件都直接可见可点、不溢出不截断，
          // 不再依赖横向滚动。
          LayoutBuilder(
            builder: (context, constraints) {
              final metrics = _FilterPillMetrics.forWidth(constraints.maxWidth);
              final pills = <Widget>[
                _buildFilterPill(
                  key: const ValueKey('download-category-filter'),
                  icon: Icons.folder_outlined,
                  label: _filterChipLabel(_categoryFilter, '分类'),
                  active: _categoryFilter.isNotEmpty,
                  onTap: _showCategorySheet,
                  metrics: metrics,
                ),
                if (_supportsTags)
                  _buildFilterPill(
                    key: const ValueKey('download-tag-filter'),
                    icon: Icons.label_outlined,
                    label: _filterChipLabel(_tagFilter, '标签'),
                    active: _tagFilter.isNotEmpty,
                    onTap: _showTagSheet,
                    metrics: metrics,
                  ),
                _buildStatusFilter(metrics),
                _buildSortFilter(metrics),
              ];
              final children = <Widget>[];
              for (var i = 0; i < pills.length; i++) {
                if (i > 0) {
                  children.add(SizedBox(width: metrics.betweenGap));
                }
                children.add(
                  metrics.fillWidth
                      ? Expanded(child: pills[i])
                      : Flexible(child: pills[i]),
                );
              }
              return Row(children: children);
            },
          ),
          // 筛选栏与下方任务列表之间留出清晰间距，避免列表卡片紧贴胶囊。
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildDiskWarningBanner() {
    return Material(
      color: Theme.of(context).colorScheme.errorContainer,
      child: InkWell(
        onTap: () {
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const DownloadHealthPage()));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(
                Icons.warning_amber,
                size: 16,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '磁盘空间不足：剩余 ${Formatters.dataFromBytes(_serverState!.freeSpaceOnDisk)}，点击查看详情',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSeedHealthBanner() {
    return Material(
      color: Colors.green.withValues(alpha: 0.12),
      child: InkWell(
        onTap: () {
          Navigator.of(
            context,
          ).push(MaterialPageRoute(builder: (_) => const DownloadHealthPage()));
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.eco, size: 16, color: Colors.green.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${_readyToDelete.length} 个任务已达可删种标准，点击查看',
                  style: TextStyle(fontSize: 12, color: Colors.green.shade800),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAllTasksList() {
    // 过滤与全选作用域共用同一份实现：屏幕上看到多少，批量操作就只能作用于多少
    // 过滤与排序由 _buildFilteredTasks 统一提供（带签名缓存）。
    final filteredTasks = _buildFilteredTasks();

    if (filteredTasks.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.inbox_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              '没有下载任务',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _searchQuery.isNotEmpty
                  ? '换个关键词试试'
                  : _categoryFilter.isNotEmpty
                  ? '试试放宽筛选面板里的分类'
                  : '下拉可刷新任务列表',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.outline,
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadTasks,
      child: DownloadTaskList(
        tasks: filteredTasks,
        onPause: _pauseTask,
        onResume: _resumeTask,
        onDelete: _confirmDelete,
        onTap: (task) {
          if (_selectionMode) {
            _toggleTaskSelection(task);
            return;
          }
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) =>
                  TrackerManagerPage(taskHash: task.hash, taskName: task.name),
            ),
          );
        },
        onLongPress: (task) {
          if (_selectionMode) {
            _toggleTaskSelection(task);
            return;
          }
          HapticFeedback.mediumImpact();
          setState(() {
            _selectionMode = true;
            _selectedHashes.add(task.hash);
          });
        },
        onCategory: _setTaskCategory,
        selectionMode: _selectionMode,
        selectedHashes: _selectedHashes,
        onToggleSelection: _toggleTaskSelection,
        onMoreSelection: _showPriorityMenu,
      ),
    );
  }

  // 当前任务列表里出现过的分类及其任务数（未分类 key 为空串）。
  // 「未分类」始终保留，即使当前没有未分类任务。
  Map<String, int> _categoryCounts() {
    final counts = <String, int>{'': 0};
    for (final task in _tasks) {
      final key = task.category.trim();
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final keys = counts.keys.toList()
      ..sort((a, b) {
        if (a.isEmpty) return 1;
        if (b.isEmpty) return -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return {for (final key in keys) key: counts[key]!};
  }

  String _optionLabel(String key) => key.isEmpty ? '未分类' : key;

  // 快捷按钮上的文案：只选了一个就直接显示它的名字
  String _filterChipLabel(Set<String> picked, String noun) {
    if (picked.isEmpty) return noun;
    if (picked.length == 1) return _optionLabel(picked.first);
    return '${picked.length} 个$noun';
  }

  /// 筛选栏里的胶囊型控件：分类、标签、状态和排序共用同一套尺寸，
  /// 高度、字号、内边距、圆角保持一致。
  Widget _buildFilterPill({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
    String? tooltip,
    required _FilterPillMetrics metrics,
  }) {
    final m = metrics;
    final scheme = Theme.of(context).colorScheme;
    final foreground = active ? PigeonPalette.ink : scheme.onSurface;
    final pill = SizedBox(
      key: key,
      height: 32,
      child: Material(
        color: active ? PigeonPalette.gold : scheme.surfaceContainerHighest,
        shape: StadiumBorder(
          side: BorderSide(
            color: active
                ? PigeonPalette.ink.withValues(alpha: 0.28)
                : scheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: m.horizontalPadding),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (m.showLeadingIcon) ...[
                  Icon(icon, size: m.iconSize, color: foreground),
                  SizedBox(width: m.contentGap),
                ],
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: foreground,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(Icons.expand_more, size: m.arrowSize, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
    return tooltip == null ? pill : Tooltip(message: tooltip, child: pill);
  }

  /// 筛选栏下拉菜单共用样式：圆角 16、内边距 6、信鸽纸面底色。
  MenuStyle _filterMenuStyle(ColorScheme scheme) => MenuStyle(
    minimumSize: const WidgetStatePropertyAll(Size(132, 0)),
    maximumSize: const WidgetStatePropertyAll(Size(160, 520)),
    padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
    backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
    ),
  );

  /// 筛选栏里的下拉胶囊控件：状态筛选和排序共用同一套触发器与菜单样式。
  Widget _buildFilterMenuPill({
    required Key key,
    required IconData icon,
    required String label,
    required bool active,
    required String tooltip,
    required List<Widget> menuChildren,
    required _FilterPillMetrics metrics,
  }) {
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      consumeOutsideTap: true,
      style: _filterMenuStyle(Theme.of(context).colorScheme),
      menuChildren: menuChildren,
      builder: (context, controller, _) => _buildFilterPill(
        key: key,
        icon: icon,
        label: label,
        active: active,
        tooltip: tooltip,
        metrics: metrics,
        onTap: () => controller.isOpen ? controller.close() : controller.open(),
      ),
    );
  }

  /// 状态筛选合并为一个下拉切换控件：全部 / 下载中 / 做种中 / 已暂停 / 已完成
  Widget _buildStatusFilter(_FilterPillMetrics metrics) {
    return _buildFilterMenuPill(
      key: const ValueKey('download-status-filter'),
      icon: Icons.flag_outlined,
      label: _statusFilter.label,
      active: _statusFilter != TaskFilter.all,
      tooltip: '状态筛选',
      metrics: metrics,
      menuChildren: [
        for (final filter in TaskFilter.values)
          MenuItemButton(
            key: ValueKey('download-status-option-${filter.name}'),
            onPressed: () {
              setState(() {
                _statusFilter = filter;
              });
              _pruneSelectionToVisible();
            },
            style: pigeonMenuStyle(context, _statusFilter == filter),
            trailingIcon: _statusFilter == filter ? const PigeonCheck() : null,
            child: Text(filter.label),
          ),
      ],
    );
  }

  /// 排序下拉控件：字段与升降序选项与旧按钮完全一致。
  Widget _buildSortFilter(_FilterPillMetrics metrics) {
    const fields = [
      SortField.addedOn,
      SortField.completionOn,
      SortField.dlSpeed,
      SortField.upSpeed,
      SortField.ratio,
      SortField.size,
      SortField.progress,
      SortField.name,
    ];
    return _buildFilterMenuPill(
      key: const ValueKey('download-sort-filter'),
      icon: Icons.sort,
      label: '排序',
      // 偏离默认的「添加时间」「降序」时高亮，和状态筛选一致。
      active: _sortField != SortField.addedOn || _sortAscending,
      tooltip: '排序',
      metrics: metrics,
      menuChildren: [
        for (final field in fields)
          MenuItemButton(
            key: ValueKey('download-sort-field-${field.name}'),
            onPressed: () => setState(() => _sortField = field),
            style: pigeonMenuStyle(context, _sortField == field),
            trailingIcon: _sortField == field ? const PigeonCheck() : null,
            child: Text(field.label),
          ),
        const Divider(),
        for (final ascending in [true, false])
          MenuItemButton(
            key: ValueKey('download-sort-order-${ascending ? 'asc' : 'desc'}'),
            onPressed: () => setState(() => _sortAscending = ascending),
            style: pigeonMenuStyle(context, _sortAscending == ascending),
            trailingIcon: _sortAscending == ascending
                ? const PigeonCheck()
                : null,
            child: Text(ascending ? '升序' : '降序'),
          ),
      ],
    );
  }

  Map<String, int> _tagCounts() {
    final counts = <String, int>{};
    for (final task in _tasks) {
      for (final raw in task.tags) {
        final tag = raw.trim();
        if (tag.isEmpty) continue;
        counts[tag] = (counts[tag] ?? 0) + 1;
      }
    }
    final keys = counts.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return {for (final key in keys) key: counts[key]!};
  }

  void _applyCategoryFilter(Iterable<String> keys) {
    setState(() {
      _categoryFilter
        ..clear()
        ..addAll(keys);
    });
    StorageService.instance.saveDownloadTasksCategoryFilter(
      _categoryFilter.toList(),
    );
    _pruneSelectionToVisible();
  }

  void _applyTagFilter(Iterable<String> keys) {
    setState(() {
      _tagFilter
        ..clear()
        ..addAll(keys);
    });
    StorageService.instance.saveDownloadTasksTagFilter(_tagFilter.toList());
    _pruneSelectionToVisible();
  }

  void _showCategorySheet() => _showPickSheet(
    title: '分类',
    icon: Icons.folder_outlined,
    searchHint: '搜索分类',
    options: _categoryCounts(),
    initial: _categoryFilter,
    single: true,
    onApply: _applyCategoryFilter,
  );

  void _showTagSheet() => _showPickSheet(
    title: '标签',
    icon: Icons.label_outline,
    searchHint: '搜索标签',
    options: _tagCounts(),
    initial: _tagFilter,
    onApply: _applyTagFilter,
  );

  /// 搜索 + 选择 + 清除/应用 的草稿态面板，分类（单选）和标签（多选）共用一套。
  Future<void> _showPickSheet({
    required String title,
    required IconData icon,
    required String searchHint,
    required Map<String, int> options,
    required Set<String> initial,
    required void Function(Iterable<String> keys) onApply,
    bool single = false,
  }) async {
    final allKeys = options.keys.toSet();
    final remembered = initial.where(allKeys.contains).toSet();
    // 单选面板里空集就是「全部」，所以「全部」项是否选中直接看 draft 是否为空
    final draft = single
        ? (remembered.isEmpty ? <String>{} : {remembered.first})
        : (remembered.isEmpty ? allKeys.toSet() : remembered);
    final searchController = TextEditingController();
    var query = '';

    final picked = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            final scheme = Theme.of(sheetContext).colorScheme;
            final shown = query.isEmpty
                ? options.entries.toList()
                : options.entries
                      .where(
                        (e) =>
                            _optionLabel(e.key).toLowerCase().contains(query),
                      )
                      .toList();
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Material(
                color: scheme.surfaceContainerHigh,
                borderRadius: BorderRadius.circular(24),
                clipBehavior: Clip.antiAlias,
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(sheetContext).size.height * 0.82,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
                        child: Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(icon, color: scheme.primary),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              title,
                              style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                        child: SizedBox(
                          height: 48,
                          child: TextField(
                            controller: searchController,
                            style: const TextStyle(fontSize: 15),
                            onChanged: (value) {
                              query = value.trim().toLowerCase();
                              setSheetState(() {});
                            },
                            decoration: InputDecoration(
                              hintText: searchHint,
                              hintStyle: TextStyle(color: scheme.outline),
                              prefixIcon: Icon(
                                Icons.search,
                                size: 20,
                                color: scheme.outline,
                              ),
                              filled: true,
                              fillColor: scheme.surfaceContainerHighest,
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(14),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Flexible(
                        child: shown.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.only(bottom: 28),
                                child: Center(
                                  child: Text(
                                    options.isEmpty ? '暂无$title' : '没有匹配的结果',
                                    style: TextStyle(color: scheme.outline),
                                  ),
                                ),
                              )
                            : ListView.builder(
                                padding: const EdgeInsets.only(bottom: 8),
                                itemCount: shown.length + (single ? 1 : 0),
                                itemBuilder: (context, index) {
                                  final isAll = single && index == 0;
                                  final entry = isAll
                                      ? null
                                      : shown[index - (single ? 1 : 0)];
                                  final selected = isAll
                                      ? draft.isEmpty
                                      : draft.contains(entry!.key);
                                  return Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      12,
                                      0,
                                      12,
                                      6,
                                    ),
                                    child: Material(
                                      color: selected
                                          ? scheme.primary.withValues(
                                              alpha: 0.12,
                                            )
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(14),
                                      clipBehavior: Clip.antiAlias,
                                      child: InkWell(
                                        onTap: () {
                                          setSheetState(() {
                                            if (single) {
                                              draft.clear();
                                              if (entry != null) {
                                                draft.add(entry.key);
                                              }
                                              return;
                                            }
                                            if (!draft.remove(entry!.key)) {
                                              draft.add(entry.key);
                                            }
                                          });
                                        },
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 16,
                                            vertical: 18,
                                          ),
                                          child: Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  isAll
                                                      ? '全部'
                                                      : '${_optionLabel(entry!.key)} (${entry.value})',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 17,
                                                    color: selected
                                                        ? scheme.primary
                                                        : scheme.onSurface,
                                                  ),
                                                ),
                                              ),
                                              Icon(
                                                selected
                                                    ? Icons.check_circle
                                                    : Icons
                                                          .radio_button_unchecked,
                                                size: 26,
                                                color: selected
                                                    ? scheme.primary
                                                    : scheme.outline,
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
                        child: Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 52,
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor:
                                        scheme.surfaceContainerHighest,
                                    foregroundColor: scheme.onSurface,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () =>
                                      Navigator.pop(sheetContext, <String>{}),
                                  child: const Text(
                                    '清除筛选',
                                    style: TextStyle(fontSize: 16),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: SizedBox(
                                height: 52,
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(14),
                                    ),
                                  ),
                                  onPressed: () {
                                    if (single) {
                                      Navigator.pop(
                                        sheetContext,
                                        draft.toSet(),
                                      );
                                      return;
                                    }
                                    final coversAll =
                                        allKeys.isEmpty ||
                                        allKeys.every(draft.contains);
                                    Navigator.pop(
                                      sheetContext,
                                      coversAll ? <String>{} : draft.toSet(),
                                    );
                                  },
                                  child: const Text(
                                    '应用',
                                    style: TextStyle(fontSize: 16),
                                  ),
                                ),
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
          },
        );
      },
    );

    searchController.dispose();
    if (picked != null) onApply(picked);
  }

  void _showDownloaderPicker() async {
    final configMaps = await StorageService.instance.loadDownloaderConfigs();
    final configs = configMaps
        .map((e) => DownloaderConfig.fromJson(e))
        .toList();
    final defaultId = await StorageService.instance.loadDefaultDownloaderId();

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
      useSafeArea: true,
      builder: (sheetContext) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(10),
            children: [
              ListTile(
                title: const Text(
                  '切换下载器',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
                ),
                trailing: IconButton(
                  tooltip: '关闭',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(sheetContext),
                ),
              ),
              if (configs.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Text('未配置下载器'),
                ),
              ...configs.map((config) {
                final isActive = config.id == defaultId;
                return ListTile(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  tileColor: isActive
                      ? Color.lerp(
                          Theme.of(context).colorScheme.surfaceContainerLow,
                          PigeonPalette.gold,
                          .23,
                        )
                      : null,
                  leading: DownloaderUtils.getDownloaderIcon(config.type),
                  trailing: isActive ? const PigeonCheck() : null,
                  title: Text(config.name),
                  subtitle: Text('${config.type.displayName} - ${config.host}'),
                  onTap: () async {
                    Navigator.pop(sheetContext);
                    if (!isActive) {
                      await StorageService.instance.saveDownloaderConfigs(
                        configs,
                        defaultId: config.id,
                      );
                      DownloaderService.instance.notifyConfigChanged(config.id);
                      if (mounted) {
                        NotificationHelper.showInfo(
                          context,
                          '已切换至 ${config.name}',
                        );
                      }
                    }
                  },
                );
              }),
              const Divider(height: 1),
              ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                leading: const Icon(Icons.settings_outlined),
                title: const Text('qBittorrent 设置'),
                subtitle: const Text('服务器偏好、限速等'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const QbSettingsPage()),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // 确认删除
  void _confirmDelete(DownloadTask task) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除任务'),
        content: const Text('是否同时删除文件？'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _deleteTask(task.hash, false);
            },
            child: const Text('仅任务'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
              _deleteTask(task.hash, true);
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('同时删除文件'),
          ),
        ],
      ),
    );
  }
}

/// 筛选栏胶囊在不同宽度下的密度参数：宽屏保持内容自适应，
/// 窄屏按可用宽度等分并收紧内边距；320dp 一档隐藏前置图标。
class _FilterPillMetrics {
  const _FilterPillMetrics({
    required this.fillWidth,
    required this.showLeadingIcon,
    required this.horizontalPadding,
    required this.iconSize,
    required this.contentGap,
    required this.arrowSize,
    required this.betweenGap,
  });

  final bool fillWidth;
  final bool showLeadingIcon;
  final double horizontalPadding;
  final double iconSize;
  final double contentGap;
  final double arrowSize;
  final double betweenGap;

  static _FilterPillMetrics forWidth(double width) {
    if (width >= 440) {
      return const _FilterPillMetrics(
        fillWidth: false,
        showLeadingIcon: true,
        horizontalPadding: 10,
        iconSize: 13,
        contentGap: 4,
        arrowSize: 14,
        betweenGap: 8,
      );
    }
    return _FilterPillMetrics(
      fillWidth: true,
      showLeadingIcon: width >= 330,
      horizontalPadding: 3,
      iconSize: 12,
      contentGap: 2,
      arrowSize: 12,
      betweenGap: 4,
    );
  }
}

class DownloadTaskList extends StatelessWidget {
  const DownloadTaskList({
    super.key,
    required this.tasks,
    required this.onPause,
    required this.onResume,
    required this.onDelete,
    this.onTap,
    this.onLongPress,
    this.onCategory,
    this.selectionMode = false,
    this.selectedHashes = const {},
    this.onToggleSelection,
    this.onMoreSelection,
  });

  final List<DownloadTask> tasks;
  final ValueChanged<String> onPause, onResume;
  final ValueChanged<DownloadTask> onDelete;
  final ValueChanged<DownloadTask>? onTap;
  final ValueChanged<DownloadTask>? onLongPress;
  final ValueChanged<DownloadTask>? onCategory;
  final bool selectionMode;
  final Set<String> selectedHashes;
  final ValueChanged<DownloadTask>? onToggleSelection;
  final VoidCallback? onMoreSelection;

  @override
  Widget build(BuildContext context) {
    final wide = ScreenUtils.isLargeScreen(context);
    final list = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.only(bottom: wide ? 0 : 24),
      itemCount: tasks.length,
      separatorBuilder: (_, _) =>
          wide ? const Divider(height: 1) : const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final task = tasks[index];
        if (wide) {
          final row = _row(context, task);
          if (onTap == null && onLongPress == null) return row;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap?.call(task),
            onLongPress: () => onLongPress?.call(task),
            child: row,
          );
        }
        return KeyedSubtree(
          key: ValueKey('task_${task.hash}'),
          child: _card(context, task),
        );
      },
    );
    if (!wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: list,
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final table = Card(
          margin: const EdgeInsets.fromLTRB(24, 16, 24, 16),
          child: Column(
            children: [
              _row(context, null),
              const Divider(height: 1),
              Expanded(child: list),
            ],
          ),
        );
        if (box.maxWidth >= 820) return table;
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(width: 820, child: table),
        );
      },
    );
  }

  Widget _card(BuildContext context, DownloadTask task) {
    final isSelected = selectionMode && selectedHashes.contains(task.hash);
    final card = Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: isSelected
              ? Theme.of(context).colorScheme.primary
              : Colors.transparent,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 0, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selectionMode)
                  IconButton(
                    icon: Icon(
                      isSelected
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                    ),
                    color: isSelected
                        ? Theme.of(context).colorScheme.primary
                        : Theme.of(context).colorScheme.outline,
                    tooltip: isSelected ? '取消选择' : '选择',
                    onPressed: () => onToggleSelection?.call(task),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _title(context, task),
                      if (task.category.isNotEmpty || task.tags.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: _tags(context, task),
                        ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          _badge(context, task),
                          const SizedBox(width: 8),
                          Expanded(child: _progress(task)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final value in [
                            '${FormatUtil.formatFileSize((task.size * task.progress).round())} / ${FormatUtil.formatFileSize(task.size)}',
                            '↓ ${FormatUtil.formatSpeed(task.dlspeed)}',
                            '↑ ${FormatUtil.formatSpeed(task.upspeed)}',
                          ])
                            Text(value, style: _numbers),
                        ],
                      ),
                    ],
                  ),
                ),
                if (selectionMode)
                  IconButton(
                    tooltip: '批量操作',
                    icon: const Icon(Icons.more_vert),
                    onPressed: onMoreSelection,
                  )
                else
                  _actions(context, task),
              ],
            ),
          ],
        ),
      ),
    );
    if (onTap == null && onLongPress == null) return card;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap?.call(task),
      onLongPress: () => onLongPress?.call(task),
      child: card,
    );
  }

  Widget _tags(BuildContext context, DownloadTask task) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 4,
      runSpacing: 4,
      children: [
        if (task.category.isNotEmpty)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              task.category,
              style: TextStyle(fontSize: 10, color: scheme.onPrimaryContainer),
            ),
          ),
        for (final tag in task.tags)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: scheme.secondaryContainer,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: TextStyle(
                fontSize: 10,
                color: scheme.onSecondaryContainer,
              ),
            ),
          ),
      ],
    );
  }

  static const _numbers = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  Widget _row(BuildContext context, DownloadTask? task) {
    Widget cell(double width, Widget child) => SizedBox(
      width: width,
      child: Center(child: child),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          if (selectionMode)
            cell(
              44,
              task == null
                  ? const SizedBox.shrink()
                  : IconButton(
                      icon: Icon(
                        selectedHashes.contains(task.hash)
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                      ),
                      tooltip: selectedHashes.contains(task.hash)
                          ? '取消选择'
                          : '选择',
                      onPressed: () => onToggleSelection?.call(task),
                    ),
            ),
          Expanded(
            flex: 5,
            child: task == null
                ? const Text('名称')
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _title(context, task),
                      if (task.category.isNotEmpty || task.tags.isNotEmpty)
                        _tags(context, task),
                    ],
                  ),
          ),
          cell(88, task == null ? const Text('状态') : _badge(context, task)),
          Expanded(
            flex: 4,
            child: task == null ? const Text('进度') : _progress(task),
          ),
          for (final value
              in task == null
                  ? ['大小', '下载速度', '上传速度']
                  : [
                      FormatUtil.formatFileSize(task.size),
                      FormatUtil.formatSpeed(task.dlspeed),
                      FormatUtil.formatSpeed(task.upspeed),
                    ])
            SizedBox(
              width: 96,
              child: Text(value, textAlign: TextAlign.end, style: _numbers),
            ),
          cell(
            96,
            task == null
                ? const SizedBox(height: 36, child: Center(child: Text('操作')))
                : selectionMode
                ? IconButton(
                    tooltip: '批量操作',
                    icon: const Icon(Icons.more_vert),
                    onPressed: onMoreSelection,
                  )
                : _actions(context, task),
          ),
        ],
      ),
    );
  }

  Widget _title(BuildContext context, DownloadTask task) => Tooltip(
    message: task.name,
    child: Text(
      task.name,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.bold),
    ),
  );

  Widget _badge(BuildContext context, DownloadTask task) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final label = switch (task.state) {
      DownloadTaskState.uploading ||
      DownloadTaskState.forcedUP ||
      DownloadTaskState.stalledUP => '做种中',
      DownloadTaskState.pausedDL ||
      DownloadTaskState.pausedUP ||
      DownloadTaskState.stoppedDL => '已暂停',
      DownloadTaskState.error => '错误',
      DownloadTaskState.missingFiles => '文件丢失',
      DownloadTaskState.queuedDL || DownloadTaskState.queuedUP => '排队中',
      DownloadTaskState.checkingDL ||
      DownloadTaskState.checkingUP ||
      DownloadTaskState.checkingResumeData => '校验中',
      DownloadTaskState.allocating => '分配中',
      DownloadTaskState.moving => '移动中',
      _ => DownloadTaskState.isDownloading(task.state) ? '下载中' : '未知',
    };
    final color = switch (label) {
      '做种中' => Color(dark ? 0xff85e991 : 0xff238335),
      '下载中' => Color(dark ? 0xffffa451 : 0xffbb5000),
      '错误' || '文件丢失' => Theme.of(context).colorScheme.error,
      _ => Theme.of(context).colorScheme.onSurfaceVariant,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: ShapeDecoration(
        shape: const StadiumBorder(),
        color: color.withValues(alpha: .14),
      ),
      child: Text(
        label,
        style: _numbers.copyWith(color: color, fontWeight: FontWeight.bold),
      ),
    );
  }

  Widget _progress(DownloadTask task) {
    final percent = (task.progress * 100)
        .toStringAsFixed(1)
        .replaceFirst(RegExp(r'\.0$'), '');
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 10,
              color: Colors.grey.withValues(alpha: .2),
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: task.progress.clamp(0, 1),
                child: Container(
                  decoration: const ShapeDecoration(
                    shape: StadiumBorder(),
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xffffbb50), Color(0xffff861a)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 48,
          child: Text('$percent%', textAlign: TextAlign.end, style: _numbers),
        ),
      ],
    );
  }

  Widget _actions(BuildContext context, DownloadTask task) {
    final resume =
        DownloadTaskState.isPaused(task.state) ||
        const {
          DownloadTaskState.queuedUP,
          DownloadTaskState.error,
          DownloadTaskState.stoppedDL,
          DownloadTaskState.missingFiles,
        }.contains(task.state);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: resume ? '恢复' : '暂停',
          onPressed: () => (resume ? onResume : onPause)(task.hash),
          icon: CircleAvatar(
            radius: 16,
            backgroundColor: const Color(0xffffe5b0),
            foregroundColor: const Color(0xffbb5000),
            child: Icon(
              resume ? Icons.play_arrow_rounded : Icons.pause_rounded,
            ),
          ),
        ),
        PopupMenuButton<String>(
          tooltip: '更多操作',
          icon: const Icon(Icons.more_horiz),
          onSelected: (value) {
            if (value == 'delete') {
              onDelete(task);
              return;
            }
            if (value == 'category') {
              onCategory?.call(task);
              return;
            }
            showDialog<void>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(task.name),
                scrollable: true,
                content: Text(
                  [
                    if (task.category.isNotEmpty) '分类  ${task.category}',
                    if (task.tags.isNotEmpty) '标签  ${task.tags.join('、')}',
                    '已上传  ${FormatUtil.formatFileSize(task.uploaded)}',
                    '分享率  ${task.ratio.toStringAsFixed(2)}',
                    if (task.eta > 0 && task.eta < kInfinityEtaInSeconds)
                      '剩余时间  ${FormatUtil.formatEta(task.eta)}',
                  ].join('\n'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            );
          },
          itemBuilder: (_) => [
            if (onCategory != null)
              const PopupMenuItem(value: 'category', child: Text('修改分类')),
            const PopupMenuItem(value: 'details', child: Text('任务详情')),
            const PopupMenuItem(value: 'delete', child: Text('删除任务')),
          ],
        ),
      ],
    );
  }
}
