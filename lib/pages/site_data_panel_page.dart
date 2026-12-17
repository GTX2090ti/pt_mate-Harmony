import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/app_models.dart';
import '../services/settings/display_settings_manager.dart';
import '../services/site_data_history_service.dart';
import '../services/site_health_refresh_service.dart';
import '../services/storage/storage_service.dart';
import '../utils/format.dart';
import '../widgets/trend_sparkline.dart';

/// 站点数据面板：聚合各站用户数据（上传/下载/魔力/分享率），
/// 依赖站点健康检查拉取的 MemberProfile，并绘制历史趋势。
class SiteDataPanelPage extends StatefulWidget {
  const SiteDataPanelPage({super.key});

  @override
  State<SiteDataPanelPage> createState() => _SiteDataPanelPageState();
}

class _SiteDataPanelPageState extends State<SiteDataPanelPage> {
  bool _loading = true;
  bool _refreshing = false;
  String _refreshProgress = '';
  bool _trendByBonus = false; // false=上传量趋势，true=魔力值趋势

  /// 列表筛选：站点名关键字、排序方式、只看异常。
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _sortBy = 'uploaded'; // uploaded | bonus | ratio | seedingSize | name
  bool _onlyIssue = false;

  /// 站点展示数据：最新 profile + 历史序列。
  List<_SiteEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _reload() async {
    final storage = StorageService.instance;
    final statuses = await storage.loadHealthStatuses();
    final history = await SiteDataHistoryService.instance.loadAll();
    final sites =
        storage.siteConfigsCache ??
        await storage.loadSiteConfigs(includeApiKeys: false);
    final siteNameById = {for (final s in sites) s.id: s.name};
    final siteColorById = {
      for (final s in sites)
        if (s.siteColor != null) s.id: Color(s.siteColor!),
    };

    final entries = <_SiteEntry>[];
    final seen = <String>{};
    statuses.forEach((siteId, statusJson) {
      final status = HealthStatus.fromJson(statusJson);
      final profile = status.profile;
      final series = history[siteId];
      if (profile == null && (series == null || series.points.isEmpty)) {
        return;
      }
      seen.add(siteId);
      entries.add(
        _SiteEntry(
          siteId: siteId,
          siteName: siteNameById[siteId] ?? siteId,
          siteColor: siteColorById[siteId],
          status: status,
          series: series,
        ),
      );
    });
    // 有历史但健康状态里暂无 profile 的站点（如刷新失败但旧快照还在）
    history.forEach((siteId, series) {
      if (seen.contains(siteId) || series.points.isEmpty) return;
      entries.add(
        _SiteEntry(
          siteId: siteId,
          siteName: siteNameById[siteId] ?? siteId,
          siteColor: siteColorById[siteId],
          status: null,
          series: series,
        ),
      );
    });

    // 上传量大的排前面
    entries.sort((a, b) => b.currentUploaded.compareTo(a.currentUploaded));

    if (!mounted) return;
    setState(() {
      _entries = entries;
      _loading = false;
    });
  }

  Future<void> _refreshAll() async {
    if (_refreshing) return;
    setState(() {
      _refreshing = true;
      _refreshProgress = '准备刷新...';
    });
    try {
      await SiteHealthRefreshService.instance.refreshAllSites(
        force: true,
        onStatus: (siteId, status) {
          if (!mounted) return;
          final name = _entries
              .firstWhere(
                (e) => e.siteId == siteId,
                orElse: () => _SiteEntry(
                  siteId: siteId,
                  siteName: siteId,
                  status: status,
                ),
              )
              .siteName;
          setState(() {
            _refreshProgress =
                '${status.ok ? '✓' : '✗'} $name (${status.message ?? ''})';
          });
        },
      );
    } catch (error) {
      // 单站异常会中断整轮刷新；至少让用户看到原因，而不是静默失败。
      if (mounted) {
        _showMessage('刷新失败：${_describeError(error)}');
      }
    } finally {
      if (mounted) {
        setState(() => _refreshing = false);
      }
      await _reload();
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 4)),
    );
  }

  String _describeError(Object error) {
    if (error is SecureStorageUnavailableException) {
      final code = error.code.isEmpty ? '未知' : error.code;
      return '安全存储异常（$code）';
    }
    return error.toString();
  }

  /// 应用搜索/异常筛选并按当前排序方式排序后的列表。
  List<_SiteEntry> get _visibleEntries {
    final query = _searchQuery.trim().toLowerCase();
    final list = _entries.where((e) {
      if (query.isNotEmpty && !e.siteName.toLowerCase().contains(query)) {
        return false;
      }
      if (_onlyIssue && !e.hasError) return false;
      return true;
    }).toList();

    int compare(_SiteEntry a, _SiteEntry b) {
      switch (_sortBy) {
        case 'bonus':
          return b.currentBonus.compareTo(a.currentBonus);
        case 'ratio':
          return b.currentRatio.compareTo(a.currentRatio);
        case 'seedingSize':
          return (b.seedingSize ?? 0).compareTo(a.seedingSize ?? 0);
        case 'name':
          return a.siteName.compareTo(b.siteName);
        case 'uploaded':
        default:
          return b.currentUploaded.compareTo(a.currentUploaded);
      }
    }

    list.sort(compare);
    return list;
  }

  int get _issueCount => _entries.where((e) => e.hasError).length;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final maskUserId = context.select<DisplaySettingsManager, bool>(
      (settings) => settings.maskSiteUserId,
    );
    final visibleEntries = _visibleEntries;
    return Scaffold(
      appBar: AppBar(
        title: const Text('站点数据'),
        actions: [
          IconButton(
            icon: Icon(
              maskUserId ? Icons.visibility_off : Icons.visibility,
            ),
            tooltip: maskUserId ? '显示用户名/ID' : '用户名/ID 打码',
            onPressed: () => context.read<DisplaySettingsManager>()
                .setMaskSiteUserId(!maskUserId),
          ),
          if (_refreshing)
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
              tooltip: '刷新全部站点数据',
              onPressed: _refreshAll,
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _reload,
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  _buildSummaryCard(colorScheme),
                  if (_refreshing)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        _refreshProgress,
                        style: Theme.of(context).textTheme.bodySmall,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  if (_entries.isNotEmpty) _buildFilterRow(colorScheme),
                  if (_entries.isNotEmpty &&
                      (_searchQuery.trim().isNotEmpty || _onlyIssue))
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 2),
                      child: Text(
                        '显示 ${visibleEntries.length} / ${_entries.length} 个站点',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                  _buildTrendToggle(colorScheme),
                  if (_entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 48),
                      child: Column(
                        children: [
                          Icon(
                            Icons.query_stats,
                            size: 64,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            '还没有站点数据\n添加站点并完成健康检查后，这里会展示各站上传、魔力与趋势',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colorScheme.outline),
                          ),
                        ],
                      ),
                    )
                  else if (visibleEntries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 32),
                      child: Column(
                        children: [
                          Icon(
                            Icons.filter_alt_off_outlined,
                            size: 48,
                            color: colorScheme.outline,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '没有符合条件的站点',
                            style: TextStyle(color: colorScheme.outline),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              _searchQuery = '';
                              _searchController.clear();
                              _onlyIssue = false;
                            }),
                            child: const Text('清除筛选'),
                          ),
                        ],
                      ),
                    )
                  else
                    ...visibleEntries.map(
                      (e) => _buildSiteCard(e, maskUserId: maskUserId),
                    ),
                  if (_entries.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        '趋势数据来自站点健康检查（约每天一次）与手动刷新，使用越久曲线越完整。',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildSummaryCard(ColorScheme colorScheme) {
    final sites = _entries;
    final totalUp = sites.fold<int>(0, (s, e) => s + e.currentUploaded);
    final totalDown = sites.fold<int>(0, (s, e) => s + e.currentDownloaded);
    final totalBonus = sites.fold<double>(0, (s, e) => s + e.currentBonus);
    final totalSeeding = sites.fold<int>(0, (s, e) => s + (e.seedingSize ?? 0));
    final overallRatio = totalDown > 0
        ? totalUp / totalDown
        : (totalUp > 0 ? double.infinity : 0.0);

    return Container(
      margin: EdgeInsets.zero,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            colorScheme.primaryContainer.withValues(alpha: 0.55),
            colorScheme.surfaceContainerHigh,
          ],
        ),
        border: Border.all(color: colorScheme.primary.withValues(alpha: 0.12)),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                '全站汇总',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: colorScheme.surface.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '${sites.length} 个站点',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _SummaryCell(
                  label: '总上传',
                  value: Formatters.dataFromBytes(totalUp),
                ),
              ),
              Expanded(
                child: _SummaryCell(
                  label: '总下载',
                  value: Formatters.dataFromBytes(totalDown),
                ),
              ),
              Expanded(
                child: _SummaryCell(
                  label: '全站分享率',
                  value: overallRatio == double.infinity
                      ? '∞'
                      : overallRatio.toStringAsFixed(2),
                  valueColor: _ratioColor(colorScheme, overallRatio),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _SummaryCell(
                  label: '总魔力',
                  value: Formatters.bonus(totalBonus),
                ),
              ),
              Expanded(
                child: _SummaryCell(
                  label: '总做种体积',
                  value: totalSeeding > 0
                      ? Formatters.dataFromBytes(totalSeeding)
                      : '—',
                ),
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ],
      ),
    );
  }

  /// 分享率配色：≥1 绿色，≥0.5 橙色，其余红色。
  Color _ratioColor(ColorScheme colorScheme, double ratio) {
    if (ratio >= 1.0) return const Color(0xFF66BB6A);
    if (ratio >= 0.5) return const Color(0xFFFFA726);
    return colorScheme.error;
  }

  /// 数据点至少两个且确有变化时才值得画曲线。
  bool _hasVariation(List<double> values) =>
      values.length >= 2 && values.toSet().length > 1;

  Widget _buildFilterRow(ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: SizedBox(
              height: 38,
              child: TextField(
                controller: _searchController,
                onChanged: (v) => setState(() => _searchQuery = v),
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: '搜索站点',
                  hintStyle: const TextStyle(fontSize: 13),
                  prefixIcon: const Icon(Icons.search, size: 18),
                  prefixIconConstraints: const BoxConstraints(
                    minWidth: 34,
                    minHeight: 34,
                  ),
                  suffixIcon: _searchQuery.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close, size: 16),
                          tooltip: '清除',
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        ),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (_issueCount > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilterChip(
                label: Text(
                  '异常 $_issueCount',
                  style: const TextStyle(fontSize: 12),
                ),
                selected: _onlyIssue,
                visualDensity: VisualDensity.compact,
                labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                showCheckmark: false,
                onSelected: (v) => setState(() => _onlyIssue = v),
                backgroundColor: colorScheme.surfaceContainerHigh,
                selectedColor: colorScheme.errorContainer,
                labelStyle: TextStyle(
                  fontSize: 12,
                  color: _onlyIssue
                      ? colorScheme.onErrorContainer
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          _buildSortMenu(colorScheme),
        ],
      ),
    );
  }

  Widget _buildSortMenu(ColorScheme colorScheme) {
    const options = {
      'uploaded': '上传量',
      'bonus': '魔力值',
      'ratio': '分享率',
      'seedingSize': '做种体积',
      'name': '站点名称',
    };
    final currentLabel = options[_sortBy] ?? '上传量';
    return PopupMenuButton<String>(
      tooltip: '排序：$currentLabel',
      initialValue: _sortBy,
      onSelected: (v) => setState(() => _sortBy = v),
      itemBuilder: (context) => options.entries
          .map(
            (e) => PopupMenuItem<String>(
              value: e.key,
              child: Row(
                children: [
                  Expanded(child: Text(e.value)),
                  if (_sortBy == e.key)
                    Icon(Icons.check, size: 16, color: colorScheme.primary),
                ],
              ),
            ),
          )
          .toList(),
      child: Container(
        height: 38,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          border: Border.all(color: colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.sort, size: 18, color: colorScheme.onSurfaceVariant),
            const SizedBox(width: 4),
            Text(
              currentLabel,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTrendToggle(ColorScheme colorScheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 8),
      child: Row(
        children: [
          Text('趋势指标', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(width: 8),
          Expanded(
            child: SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('上传量')),
                ButtonSegment(value: true, label: Text('魔力值')),
              ],
              selected: {_trendByBonus},
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 12)),
              ),
              onSelectionChanged: (selection) =>
                  setState(() => _trendByBonus = selection.first),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSiteCard(_SiteEntry entry, {required bool maskUserId}) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = entry.siteColor ?? colorScheme.primary;
    final trendValues = _trendByBonus ? entry.bonusTrend : entry.uploadTrend;
    final updatedAt = entry.latestUpdated;
    final delta = entry.deltaSince(
      DateTime.now().subtract(const Duration(days: 1)),
      isBonus: _trendByBonus,
    );
    // 只有数据点足够且确有变化时才画曲线，避免一两条重合数据画出一条假平的线。
    final hasTrend = _hasVariation(trendValues);

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _showSiteDetail(entry, maskUserId: maskUserId),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      entry.siteName,
                      style: Theme.of(context).textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (entry.hasError)
                    Icon(
                      Icons.error_outline,
                      size: 16,
                      color: colorScheme.error,
                    )
                  else if (updatedAt != null)
                    Text(
                      _formatUpdatedAgo(updatedAt),
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: colorScheme.outline,
                      ),
                    ),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: colorScheme.outline,
                  ),
                ],
              ),
              if (entry.username != null) ...[
                const SizedBox(height: 2),
                Padding(
                  padding: const EdgeInsets.only(left: 18),
                  child: Text(
                    _displayUsername(entry, maskUserId),
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              if (entry.hasError) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(right: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    entry.errorMessage ?? '刷新失败',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: colorScheme.error),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: _MetricCell(
                      label: '上传',
                      value: Formatters.dataFromBytes(entry.currentUploaded),
                    ),
                  ),
                  Expanded(
                    child: _MetricCell(
                      label: '下载',
                      value: Formatters.dataFromBytes(entry.currentDownloaded),
                    ),
                  ),
                  Expanded(
                    child: _MetricCell(
                      label: '分享率',
                      value: entry.currentRatio == double.infinity
                          ? '∞'
                          : entry.currentRatio.toStringAsFixed(2),
                      valueColor: _ratioColor(colorScheme, entry.currentRatio),
                    ),
                  ),
                  Expanded(
                    child: _MetricCell(
                      label: '魔力',
                      value: Formatters.bonus(entry.currentBonus),
                    ),
                  ),
                ],
              ),
              if ((entry.seedingSize ?? 0) > 0 ||
                  (delta != null && delta != 0)) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if ((entry.seedingSize ?? 0) > 0)
                      _InfoChip(
                        label: '做种',
                        value: Formatters.dataFromBytes(entry.seedingSize!),
                      ),
                    if (delta != null && delta != 0)
                      _InfoChip(
                        label: _trendByBonus ? '今日魔力' : '今日增量',
                        value: _trendByBonus
                            ? Formatters.bonus(delta)
                            : Formatters.dataFromBytes(delta.toInt()),
                        color: accent,
                      ),
                  ],
                ),
              ],
              if (hasTrend) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.07),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: TrendSparkline(
                    values: trendValues,
                    color: accent,
                    height: 40,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _trendByBonus ? '魔力值趋势' : '上传量趋势',
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: colorScheme.outline),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 按打码开关返回展示用的用户名/ID。
  String _displayUsername(_SiteEntry entry, bool maskUserId) {
    final username = entry.username;
    if (username == null) return '';
    return maskUserId ? Formatters.maskId(username) : username;
  }

  void _showSiteDetail(_SiteEntry entry, {required bool maskUserId}) {
    final colorScheme = Theme.of(context).colorScheme;
    final accent = entry.siteColor ?? colorScheme.primary;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        final uploadTrend = entry.uploadTrend;
        final bonusTrend = entry.bonusTrend;
        final updatedAt = entry.latestUpdated;
        final textTheme = Theme.of(sheetContext).textTheme;
        final pointCount = entry.series?.points.length ?? 0;

        Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 8),
          child: Text(text, style: textTheme.titleSmall),
        );

        Widget trendBlock({
          required List<double> values,
          required bool isBonus,
        }) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_hasVariation(values))
                TrendSparkline(values: values, color: accent, height: 72)
              else
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    values.length >= 2
                        ? '最近 ${values.length} 个记录点没有变化'
                        : '记录点不足，至少两次记录后显示曲线',
                    style: textTheme.bodySmall?.copyWith(
                      color: colorScheme.outline,
                    ),
                  ),
                ),
              if (values.length >= 2)
                _buildDeltaRow(sheetContext, entry, isBonus: isBonus),
            ],
          );
        }

        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(entry.siteName, style: textTheme.titleMedium),
                    ),
                    if (updatedAt != null)
                      Text(
                        _formatUpdatedAgo(updatedAt),
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.outline,
                        ),
                      ),
                  ],
                ),
                if (entry.username != null)
                  Padding(
                    padding: const EdgeInsets.only(left: 18, top: 2),
                    child: Text(
                      _displayUsername(entry, maskUserId),
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _MetricCell(
                              label: '上传',
                              value: Formatters.dataFromBytes(
                                entry.currentUploaded,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _MetricCell(
                              label: '下载',
                              value: Formatters.dataFromBytes(
                                entry.currentDownloaded,
                              ),
                            ),
                          ),
                          Expanded(
                            child: _MetricCell(
                              label: '分享率',
                              value: entry.currentRatio == double.infinity
                                  ? '∞'
                                  : entry.currentRatio.toStringAsFixed(2),
                              valueColor: _ratioColor(
                                colorScheme,
                                entry.currentRatio,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _MetricCell(
                              label: '魔力',
                              value: Formatters.bonus(entry.currentBonus),
                            ),
                          ),
                          Expanded(
                            child: _MetricCell(
                              label: '做种体积',
                              value: (entry.seedingSize ?? 0) > 0
                                  ? Formatters.dataFromBytes(entry.seedingSize!)
                                  : '—',
                            ),
                          ),
                          Expanded(
                            child: _MetricCell(
                              label: '记录点',
                              value: '$pointCount',
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (entry.hasError) ...[
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: colorScheme.errorContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      entry.errorMessage ?? '刷新失败',
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.error,
                      ),
                    ),
                  ),
                ],
                sectionTitle('上传量趋势'),
                trendBlock(values: uploadTrend, isBonus: false),
                sectionTitle('魔力值趋势'),
                trendBlock(values: bonusTrend, isBonus: true),
                const SizedBox(height: 16),
                Text(
                  pointCount == 0
                      ? '还没有历史记录点，健康检查或手动刷新后会自动记录。'
                      : '最早记录于 ${_formatDate(entry.earliestPoint!.time)}，'
                            '每次健康检查（约每天一次）或手动刷新记一个点。',
                  style: textTheme.bodySmall?.copyWith(
                    color: colorScheme.outline,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDeltaRow(
    BuildContext sheetContext,
    _SiteEntry entry, {
    required bool isBonus,
  }) {
    final now = DateTime.now();
    String cell(int days) {
      final base = entry.deltaSince(
        now.subtract(Duration(days: days)),
        isBonus: isBonus,
      );
      if (base == null) return '--';
      return isBonus ? Formatters.bonus(base) : Formatters.dataFromBytes(base);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Expanded(
            child: _MetricCell(label: '今日增量', value: cell(1)),
          ),
          Expanded(
            child: _MetricCell(label: '7日增量', value: cell(7)),
          ),
          Expanded(
            child: _MetricCell(label: '30日增量', value: cell(30)),
          ),
        ],
      ),
    );
  }

  String _formatUpdatedAgo(DateTime time) {
    final diff = DateTime.now().difference(time);
    if (diff.inMinutes < 1) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
    if (diff.inHours < 24) return '${diff.inHours}小时前';
    return '${diff.inDays}天前';
  }

  String _formatDate(DateTime time) => '${time.month}/${time.day}';
}

class _SiteEntry {
  final String siteId;
  final String siteName;
  final Color? siteColor;
  final HealthStatus? status;
  final SiteDataSeries? series;

  const _SiteEntry({
    required this.siteId,
    required this.siteName,
    this.siteColor,
    this.status,
    this.series,
  });

  MemberProfile? get profile => status?.profile;
  bool get hasError => status != null && !status!.ok;
  String? get errorMessage => status?.message;
  String? get username => profile?.username ?? status?.username;
  DateTime? get latestUpdated {
    final fromStatus = status?.updatedAt;
    final fromSeries = series?.latest?.time;
    if (fromStatus == null) return fromSeries;
    if (fromSeries == null) return fromStatus;
    return fromStatus.isAfter(fromSeries) ? fromStatus : fromSeries;
  }

  SiteDataPoint? get earliestPoint {
    final points = series?.points;
    if (points == null || points.isEmpty) return null;
    return points.first;
  }

  SiteDataPoint? get _current {
    if (profile != null) {
      return SiteDataPoint.fromProfile(profile!);
    }
    return series?.latest;
  }

  int get currentUploaded => _current?.uploadedBytes ?? 0;
  int get currentDownloaded => _current?.downloadedBytes ?? 0;
  double get currentBonus => _current?.bonus ?? 0;
  double get currentRatio => profile?.shareRate ?? _current?.shareRate ?? 0.0;
  int? get seedingSize =>
      profile?.seedingSizeBytes ?? _current?.seedingSizeBytes;

  List<double> get uploadTrend =>
      series?.points.map((p) => p.uploadedBytes.toDouble()).toList() ??
      const [];
  List<double> get bonusTrend =>
      series?.points.map((p) => p.bonus).toList() ?? const [];

  /// 距 [since] 的增量；无更早数据点时返回 null。
  double? deltaSince(DateTime since, {required bool isBonus}) {
    final points = series?.points;
    if (points == null || points.isEmpty) return null;
    SiteDataPoint? base;
    for (final p in points) {
      if (p.time.isBefore(since)) {
        base = p;
      } else {
        break;
      }
    }
    final latest = points.last;
    if (base == null) {
      // 全部数据点都在窗口内：无法计算增量
      return null;
    }
    return isBonus
        ? latest.bonus - base.bonus
        : (latest.uploadedBytes - base.uploadedBytes).toDouble();
  }
}

class _SummaryCell extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _SummaryCell({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: valueColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _MetricCell({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: Theme.of(context).colorScheme.outline,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w500,
            color: valueColor,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }
}

/// 小号数据标签，例如「做种 1.2 TB」「今日增量 +3.4 GB」。
class _InfoChip extends StatelessWidget {
  final String label;
  final String value;
  final Color? color;

  const _InfoChip({required this.label, required this.value, this.color});

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color == null
            ? colorScheme.surfaceContainerHighest
            : color!.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label ',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: colorScheme.outline,
              fontSize: 11,
            ),
          ),
          Text(
            value,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: color ?? colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w600,
              fontSize: 11,
            ),
          ),
        ],
      ),
    );
  }
}
