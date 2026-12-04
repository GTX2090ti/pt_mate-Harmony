import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/aggregate_search_service.dart';
import '../services/free_center_service.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/theme/app_tokens.dart';
import '../services/torrent_actions.dart';
import '../widgets/torrent_list_item.dart';

/// 免费中心：聚合所有站点的当前促销种子。
///
/// - NexusPHPWeb / Web 型站点走 `spstate=2` 站点端免费过滤；
/// - API 型站点拉最新一页后客户端过滤。
/// 默认只显示下载免费（FREE / 2xFREE / ZERO），可切换为含折扣促销。
class FreeCenterPage extends StatefulWidget {
  const FreeCenterPage({super.key});

  @override
  State<FreeCenterPage> createState() => _FreeCenterPageState();
}

class _FreeCenterPageState extends State<FreeCenterPage> {
  AggregateSearchCancelToken? _cancelToken;

  bool _loading = false;
  FreeCenterProgress? _progress;
  List<FreePromotionItem> _items = [];
  final Map<String, String> _errors = {};
  DateTime? _fetchedAt;
  bool _onlyFree = true;
  String _sortBy = 'remaining'; // remaining | seeders | size | created
  String _siteFilter = ''; // 空 = 全部站点

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  /// 有缓存直接展示缓存（不自动抓取），无缓存才自动抓一次。
  Future<void> _bootstrap() async {
    final cached = await FreeCenterService.instance.loadPersistedCache();
    if (!mounted) return;
    if (cached != null) {
      setState(() {
        _items = List.of(cached.items);
        _errors
          ..clear()
          ..addAll(cached.errors);
        _fetchedAt = cached.fetchedAt;
        _loading = false;
      });
      return;
    }
    await _load();
  }

  @override
  void dispose() {
    _cancelToken?.cancel();
    super.dispose();
  }

  Future<void> _load({bool background = false}) async {
    _cancelToken?.cancel();
    final token = AggregateSearchCancelToken();
    _cancelToken = token;
    setState(() {
      _loading = true;
      _progress = null;
      if (!background) _errors.clear();
    });
    try {
      final result = await FreeCenterService.instance.fetchPromotions(
        onProgress: (p) {
          if (mounted && identical(token, _cancelToken)) {
            setState(() => _progress = p);
          }
        },
        cancelToken: token,
      );
      if (!mounted || !identical(token, _cancelToken)) return;
      setState(() {
        _items = result.items;
        _errors
          ..clear()
          ..addAll(result.errors);
        _loading = false;
        _fetchedAt = DateTime.now();
      });
    } catch (e) {
      if (!mounted || !identical(token, _cancelToken)) return;
      setState(() => _loading = false);
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text('抓取促销失败: $e')));
    }
  }

  String? get _fetchedAtLabel {
    final t = _fetchedAt;
    if (t == null) return null;
    final now = DateTime.now();
    final hhmm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final abs = (t.year == now.year &&
            t.month == now.month &&
            t.day == now.day)
        ? hhmm
        : '${t.month}/${t.day} $hhmm';
    final d = now.difference(t);
    final rel = d.inMinutes < 1
        ? '刚刚'
        : d.inMinutes < 60
        ? '${d.inMinutes} 分钟前'
        : d.inHours < 24
        ? '${d.inHours} 小时前'
        : '${d.inDays} 天前';
    return ' · 上次刷新 $abs（$rel）';
  }

  List<FreePromotionItem> get _filteredItems {
    final byType = _items
        .where(
          (item) => FreePromotionFilter.keep(item.torrent, onlyFree: _onlyFree),
        )
        .toList();
    final bySite = _siteFilter.isEmpty
        ? byType
        : byType.where((item) => item.siteId == _siteFilter).toList();

    int remainingMs(FreePromotionItem i) {
      final end = i.torrent.discountEndTime;
      if (end == null) return 1 << 62; // 无截止时间的排最后
      return end.difference(DateTime.now()).inMilliseconds;
    }

    int comparator(FreePromotionItem a, FreePromotionItem b) {
      switch (_sortBy) {
        case 'seeders':
          return b.torrent.seeders.compareTo(a.torrent.seeders);
        case 'size':
          return b.torrent.sizeBytes.compareTo(a.torrent.sizeBytes);
        case 'created':
          return b.torrent.createdDate.compareTo(a.torrent.createdDate);
        case 'remaining':
        default:
          // 快到期的排前面；没有截止时间的排最后。
          return remainingMs(a).compareTo(remainingMs(b));
      }
    }

    bySite.sort(comparator);
    return bySite;
  }

  /// 结果中出现过的站点（保持首见顺序），用于站点筛选 chips。
  List<String> get _siteIdsWithPromos {
    final ids = <String>[];
    for (final item in _items) {
      if (!ids.contains(item.siteId)) ids.add(item.siteId);
    }
    return ids;
  }

  @override
  Widget build(BuildContext context) {
    final showCoverSetting = context.select<DisplaySettingsManager, bool>(
      (settings) => settings.showCoverImages,
    );
    return Scaffold(
      appBar: AppBar(
        title: const Text('免费中心'),
        actions: [
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: '刷新',
              onPressed: () => _load(background: _items.isNotEmpty),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildProgressRow(),
          _buildFilterRow(),
          Expanded(child: _buildList(showCoverSetting)),
        ],
      ),
    );
  }

  Widget _buildProgressRow() {
    if (!_loading) {
      final promoCount = _filteredItems.length;
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                '共 $promoCount 条促销${_fetchedAtLabel ?? ''}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
            if (_errors.isNotEmpty)
              Text(
                '${_errors.length} 个站点抓取失败',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
          ],
        ),
      );
    }
    final p = _progress;
    // 已有数据显示：后台静默更新，不遮挡列表。
    if (_items.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Column(
          children: [
            Row(
              children: [
                const SizedBox(
                  width: 12,
                  height: 12,
                  child: CircularProgressIndicator(strokeWidth: 1.5),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    p == null
                        ? '正在更新促销...'
                        : '正在更新 ${p.completedSites}/${p.totalSites} 个站点',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                TextButton.icon(
                  onPressed: () => _cancelToken?.cancel(),
                  icon: const Icon(Icons.stop, size: 14),
                  label: const Text('停止', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
            LinearProgressIndicator(value: p?.progress, minHeight: 2),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  p == null
                      ? '正在抓取站点促销...'
                      : '正在抓取 ${p.completedSites}/${p.totalSites} 个站点',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              TextButton.icon(
                onPressed: () => _cancelToken?.cancel(),
                icon: const Icon(Icons.stop, size: 16),
                label: const Text('停止'),
              ),
            ],
          ),
          LinearProgressIndicator(value: p?.progress),
        ],
      ),
    );
  }

  Widget _buildFilterRow() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Row(
        children: [
          _buildTypeFilterChip(),
          const SizedBox(width: 8),
          Expanded(child: _buildSiteFilterChips()),
          _buildSortMenu(),
        ],
      ),
    );
  }

  Widget _buildTypeFilterChip() {
    final colorScheme = Theme.of(context).colorScheme;
    return InkWell(
      onTap: () => setState(() => _onlyFree = !_onlyFree),
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(AppRadius.sm),
          border: Border.all(color: colorScheme.primary.withValues(alpha: 0.5)),
        ),
        child: Text(
          _onlyFree ? '仅免费' : '含折扣',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: colorScheme.primary,
          ),
        ),
      ),
    );
  }

  Widget _buildSiteFilterChips() {
    final siteIds = _siteIdsWithPromos;
    if (siteIds.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _siteChip('', '全部'),
          for (final siteId in siteIds)
            _siteChip(
              siteId,
              _items.firstWhere((i) => i.siteId == siteId).siteName,
            ),
        ],
      ),
    );
  }

  Widget _siteChip(String siteId, String label) {
    final selected = _siteFilter == siteId;
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        selected: selected,
        visualDensity: VisualDensity.compact,
        labelPadding: const EdgeInsets.symmetric(horizontal: 8),
        onSelected: (_) => setState(() => _siteFilter = siteId),
        backgroundColor: colorScheme.surfaceContainerHigh,
        selectedColor: colorScheme.primaryContainer,
      ),
    );
  }

  Widget _buildSortMenu() {
    const options = {
      'remaining': '即将结束',
      'seeders': '做种数',
      'size': '大小',
      'created': '发布时间',
    };
    return PopupMenuButton<String>(
      tooltip: '排序',
      initialValue: _sortBy,
      onSelected: (v) => setState(() => _sortBy = v),
      icon: const Icon(Icons.sort, size: 20),
      itemBuilder: (context) => options.entries
          .map(
            (e) => PopupMenuItem<String>(
              value: e.key,
              child: Text(
                e.value,
                style: _sortBy == e.key
                    ? TextStyle(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      )
                    : null,
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildList(bool showCoverSetting) {
    final items = _filteredItems;
    if (items.isEmpty && !_loading) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.local_fire_department_outlined,
              size: 64,
              color: Theme.of(context).colorScheme.outline,
            ),
            const SizedBox(height: 12),
            Text(
              _items.isEmpty ? '暂无促销种子，点击右上角刷新' : '当前筛选下暂无结果',
              style: TextStyle(color: Theme.of(context).colorScheme.outline),
            ),
          ],
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(background: _items.isNotEmpty),
      child: ListView.builder(
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          return TorrentListItem(
            torrent: item.torrent,
            currentSite: item.siteConfig,
            isSelected: false,
            isSelectionMode: false,
            isAggregateMode: true,
            siteName: item.siteName,
            showCoverSetting: showCoverSetting,
            onTap: () async {
              await TorrentSiteActions.openDetail(
                context,
                item.torrent,
                item.siteConfig,
              );
              if (mounted) setState(() {});
            },
            onDownload: () => TorrentSiteActions.download(
              context,
              item.torrent,
              item.siteConfig,
            ),
            onToggleCollection: () async {
              await TorrentSiteActions.toggleCollection(
                context,
                item.torrent,
                item.siteConfig,
              );
              if (mounted) setState(() {});
            },
          );
        },
      ),
    );
  }
}
