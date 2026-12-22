import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/aggregate_search_service.dart';
import '../services/free_center_service.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/theme/app_tokens.dart';
import '../services/torrent_actions.dart';
import '../utils/notification_helper.dart';
import '../utils/screen_utils.dart';
import '../widgets/pigeon.dart';
import '../widgets/pigeon_dropdown.dart';
import '../widgets/pigeon_notice.dart';
import '../widgets/responsive_layout.dart';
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
  String? _siteFilter; // null = 全部站点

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
      NotificationHelper.showError(context, '抓取促销失败: $e');
    }
  }

  String? get _fetchedAtLabel {
    final t = _fetchedAt;
    if (t == null) return null;
    final now = DateTime.now();
    final hhmm =
        '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    final abs = (t.year == now.year && t.month == now.month && t.day == now.day)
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
    final siteFilter = _siteFilter;
    final bySite = siteFilter == null
        ? byType
        : byType.where((item) => item.siteId == siteFilter).toList();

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

  /// 结果中出现过的站点（保持首见顺序），用于站点筛选菜单。
  List<String> get _siteIdsWithPromos {
    final ids = <String>[];
    for (final item in _items) {
      if (!ids.contains(item.siteId)) ids.add(item.siteId);
    }
    return ids;
  }

  String _siteNameFor(String siteId) {
    for (final item in _items) {
      if (item.siteId == siteId) return item.siteName;
    }
    return siteId;
  }

  @override
  Widget build(BuildContext context) {
    final showCoverSetting = context.select<DisplaySettingsManager, bool>(
      (settings) => settings.showCoverImages,
    );
    return ResponsiveLayout(
      currentRoute: '/free_center',
      appBar: PigeonHeader(
        title: '免费中心',
        actions: [
          if (_loading)
            const SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: PigeonPalette.orange,
                  ),
                ),
              ),
            )
          else
            IconButton(
              key: const ValueKey('free-refresh'),
              icon: const Icon(Icons.refresh_rounded),
              tooltip: '刷新',
              onPressed: () => _load(background: _items.isNotEmpty),
            ),
        ],
      ),
      body: Column(
        children: [
          _buildFilterArea(),
          Expanded(child: _buildList(showCoverSetting)),
        ],
      ),
    );
  }

  Widget _buildFilterArea() {
    final wide = ScreenUtils.isLargeScreen(context);
    final horizontal = wide ? 24.0 : 12.0;
    final showErrors = !_loading && _errors.isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(horizontal, 10, horizontal, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildStatusRow(),
          const SizedBox(height: 8),
          _buildFilterPills(),
          if (showErrors) ...[
            const SizedBox(height: 8),
            PigeonNotice(
              kind: NoticeKind.warning,
              message: '${_errors.length} 个站点抓取失败',
              detail: '部分站点的促销未能获取，可点击页头刷新重试',
              onDismiss: () => setState(() => _errors.clear()),
            ),
          ],
          // 筛选栏与下方列表之间留出清晰间距，避免卡片紧贴胶囊。
          const SizedBox(height: 12),
        ],
      ),
    );
  }

  Widget _buildStatusRow() {
    final scheme = Theme.of(context).colorScheme;
    if (!_loading) {
      final promoCount = _filteredItems.length;
      return Row(
        children: [
          Icon(
            Icons.local_fire_department_rounded,
            size: 16,
            color: scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '共 $promoCount 条促销${_fetchedAtLabel ?? ''}',
              key: const ValueKey('free-summary'),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      );
    }
    final p = _progress;
    final updatingWithItems = _items.isNotEmpty;
    final label = p == null
        ? (updatingWithItems ? '正在更新促销...' : '正在抓取站点促销...')
        : (updatingWithItems
              ? '正在更新 ${p.completedSites}/${p.totalSites} 个站点'
              : '正在抓取 ${p.completedSites}/${p.totalSites} 个站点');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: PigeonPalette.orange,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            TextButton.icon(
              onPressed: () => _cancelToken?.cancel(),
              icon: const Icon(Icons.stop_rounded, size: 16),
              label: const Text('停止'),
              style: TextButton.styleFrom(
                foregroundColor: scheme.onSurfaceVariant,
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadius.pill),
          child: LinearProgressIndicator(
            value: p?.progress,
            minHeight: 4,
            color: PigeonPalette.orange,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }

  Widget _buildFilterPills() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final metrics = _FreePillMetrics.forWidth(constraints.maxWidth);
        final pills = <Widget>[
          _buildTypeFilter(metrics),
          _buildSiteFilter(metrics),
          _buildSortFilter(metrics),
        ];
        final children = <Widget>[];
        for (var i = 0; i < pills.length; i++) {
          if (i > 0) children.add(SizedBox(width: metrics.betweenGap));
          children.add(
            metrics.fillWidth
                ? Expanded(child: pills[i])
                : Flexible(child: pills[i]),
          );
        }
        return Row(children: children);
      },
    );
  }

  /// 筛选栏里的胶囊型控件：促销类型、站点和排序共用同一套尺寸，
  /// 高度、字号、内边距、圆角保持一致，与下载管理页筛选栏一致。
  Widget _buildFilterPill({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    required bool active,
    required String tooltip,
    required _FreePillMetrics metrics,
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
                        fontSize: 12,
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
    return Tooltip(message: tooltip, child: pill);
  }

  /// 筛选下拉菜单共用样式：圆角 16、内边距 6、信鸽纸面底色。
  MenuStyle _filterMenuStyle(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final screenWidth = MediaQuery.sizeOf(context).width;
    final maxWidth = (screenWidth - 32).clamp(132.0, 280.0).toDouble();
    return MenuStyle(
      minimumSize: const WidgetStatePropertyAll(Size(132, 0)),
      maximumSize: WidgetStatePropertyAll(Size(maxWidth, 520)),
      padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
      backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainerLow),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
    );
  }

  Widget _menuOptionText(String label) =>
      Text(label, maxLines: 1, overflow: TextOverflow.ellipsis);

  Widget _buildFilterMenuPill({
    required Key key,
    required IconData icon,
    required String label,
    required bool active,
    required String tooltip,
    required List<Widget> menuChildren,
    required _FreePillMetrics metrics,
  }) {
    return MenuAnchor(
      alignmentOffset: const Offset(0, 6),
      consumeOutsideTap: true,
      crossAxisUnconstrained: false,
      style: _filterMenuStyle(context),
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

  /// 促销类型：仅免费（默认）/ 含折扣，与旧开关语义一致。
  Widget _buildTypeFilter(_FreePillMetrics metrics) {
    return _buildFilterMenuPill(
      key: const ValueKey('free-type-filter'),
      icon: Icons.local_offer_outlined,
      label: _onlyFree ? '仅免费' : '含折扣',
      active: !_onlyFree,
      tooltip: '促销类型',
      metrics: metrics,
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('free-type-option-free'),
          onPressed: () => setState(() => _onlyFree = true),
          style: pigeonMenuStyle(context, _onlyFree),
          trailingIcon: _onlyFree ? const PigeonCheck() : null,
          child: _menuOptionText('仅免费'),
        ),
        MenuItemButton(
          key: const ValueKey('free-type-option-discount'),
          onPressed: () => setState(() => _onlyFree = false),
          style: pigeonMenuStyle(context, !_onlyFree),
          trailingIcon: !_onlyFree ? const PigeonCheck() : null,
          child: _menuOptionText('含折扣'),
        ),
      ],
    );
  }

  /// 站点筛选：全部站点 + 结果中出现过的站点。
  Widget _buildSiteFilter(_FreePillMetrics metrics) {
    final siteIds = _siteIdsWithPromos;
    final siteFilter = _siteFilter;
    return _buildFilterMenuPill(
      key: const ValueKey('free-site-filter'),
      icon: Icons.language_rounded,
      label: siteFilter == null ? '全部站点' : _siteNameFor(siteFilter),
      active: siteFilter != null,
      tooltip: '站点筛选',
      metrics: metrics,
      menuChildren: [
        MenuItemButton(
          key: const ValueKey('free-site-option-all'),
          onPressed: () => setState(() => _siteFilter = null),
          style: pigeonMenuStyle(context, siteFilter == null),
          trailingIcon: siteFilter == null ? const PigeonCheck() : null,
          child: _menuOptionText('全部站点'),
        ),
        for (final siteId in siteIds)
          MenuItemButton(
            key: ValueKey('free-site-option-$siteId'),
            onPressed: () => setState(() => _siteFilter = siteId),
            style: pigeonMenuStyle(context, siteFilter == siteId),
            trailingIcon: siteFilter == siteId ? const PigeonCheck() : null,
            child: _menuOptionText(_siteNameFor(siteId)),
          ),
      ],
    );
  }

  /// 排序：字段选项与旧弹出菜单完全一致。
  Widget _buildSortFilter(_FreePillMetrics metrics) {
    const options = {
      'remaining': '即将结束',
      'seeders': '做种数',
      'size': '大小',
      'created': '发布时间',
    };
    return _buildFilterMenuPill(
      key: const ValueKey('free-sort-filter'),
      icon: Icons.sort_rounded,
      label: '排序',
      active: _sortBy != 'remaining',
      tooltip: '排序',
      metrics: metrics,
      menuChildren: [
        for (final entry in options.entries)
          MenuItemButton(
            key: ValueKey('free-sort-option-${entry.key}'),
            onPressed: () => setState(() => _sortBy = entry.key),
            style: pigeonMenuStyle(context, _sortBy == entry.key),
            trailingIcon: _sortBy == entry.key ? const PigeonCheck() : null,
            child: _menuOptionText(entry.value),
          ),
      ],
    );
  }

  Widget _buildEmptyState() {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Center(
      key: const ValueKey('free-empty-state'),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: PigeonPalette.gold.withValues(alpha: dark ? .22 : .34),
              ),
              child: Icon(
                Icons.local_fire_department_rounded,
                size: 36,
                color: dark ? PigeonPalette.gold : const Color(0xffbb5000),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _items.isEmpty ? '暂无促销种子' : '当前筛选下暂无结果',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _items.isEmpty ? '点击右上角刷新，抓取各站点当前免费与折扣促销' : '试试切换站点、促销类型或排序条件',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildItem(FreePromotionItem item, bool showCoverSetting) {
    return TorrentListItem(
      key: ValueKey('free-item-${item.identity}'),
      torrent: item.torrent,
      currentSite: item.siteConfig,
      isSelected: false,
      isSelectionMode: false,
      isAggregateMode: true,
      siteName: item.siteName,
      showCoverSetting: showCoverSetting,
      presentation: TorrentListPresentation.homeCard,
      onTap: () async {
        await TorrentSiteActions.openDetail(
          context,
          item.torrent,
          item.siteConfig,
        );
        if (mounted) setState(() {});
      },
      onDownload: () =>
          TorrentSiteActions.download(context, item.torrent, item.siteConfig),
      onToggleCollection: () async {
        await TorrentSiteActions.toggleCollection(
          context,
          item.torrent,
          item.siteConfig,
        );
        if (mounted) setState(() {});
      },
    );
  }

  Widget _buildList(bool showCoverSetting) {
    final items = _filteredItems;
    if (items.isEmpty && !_loading) {
      return _buildEmptyState();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = ScreenUtils.isLargeScreen(context);
        final twoColumns =
            desktop &&
            constraints.maxWidth >= 960 &&
            MediaQuery.textScalerOf(context).scale(14) <= 18;
        final rowCount = twoColumns ? (items.length + 1) ~/ 2 : items.length;
        final list = RefreshIndicator(
          onRefresh: () => _load(background: _items.isNotEmpty),
          child: ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 24),
            itemCount: rowCount,
            itemBuilder: (context, row) {
              if (!twoColumns) {
                return _buildItem(items[row], showCoverSetting);
              }
              final first = row * 2;
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: _buildItem(items[first], showCoverSetting)),
                  Expanded(
                    child: first + 1 < items.length
                        ? _buildItem(items[first + 1], showCoverSetting)
                        : const SizedBox.shrink(),
                  ),
                ],
              );
            },
          ),
        );
        return desktop
            ? Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: list,
              )
            : list;
      },
    );
  }
}

/// 筛选栏胶囊在不同宽度下的密度参数：宽屏保持内容自适应，
/// 窄屏按可用宽度等分并收紧内边距；320dp 一档隐藏前置图标。
class _FreePillMetrics {
  const _FreePillMetrics({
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

  static _FreePillMetrics forWidth(double width) {
    if (width >= 440) {
      return const _FreePillMetrics(
        fillWidth: false,
        showLeadingIcon: true,
        horizontalPadding: 10,
        iconSize: 13,
        contentGap: 4,
        arrowSize: 14,
        betweenGap: 8,
      );
    }
    return _FreePillMetrics(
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
