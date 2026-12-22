import 'dart:async';
import 'dart:convert';

import 'package:logger/logger.dart';

import '../models/app_models.dart';
import '../utils/format.dart';
import 'aggregate_search_service.dart';
import 'api/api_service.dart';
import 'storage/storage_service.dart';

/// 免费中心单条结果：种子 + 来源站点信息
class FreePromotionItem {
  final TorrentItem torrent;
  final String siteName;
  final String siteId;
  final SiteConfig siteConfig;

  const FreePromotionItem({
    required this.torrent,
    required this.siteName,
    required this.siteId,
    required this.siteConfig,
  });

  String get identity => '$siteId:${torrent.id}';
}

/// 按促销类型筛选结果。
abstract final class FreePromotionFilter {
  /// 是否保留该种子。
  ///
  /// [onlyFree] 为 true 时只保留下载免费类（FREE / 2xFREE / ZERO），
  /// 为 false 时保留所有非普通促销（含百分比折扣、2x50% 等）。
  static bool keep(TorrentItem torrent, {required bool onlyFree}) {
    if (torrent.discount == DiscountType.normal) return false;
    if (!onlyFree) return true;
    return torrent.discount.isDownloadFree;
  }
}

/// 免费中心进度
class FreeCenterProgress {
  final int totalSites;
  final int completedSites;
  final String? currentSite;
  final bool isCompleted;

  const FreeCenterProgress({
    required this.totalSites,
    required this.completedSites,
    this.currentSite,
    this.isCompleted = false,
  });

  double get progress => totalSites > 0 ? completedSites / totalSites : 0.0;
}

/// 免费中心抓取结果
class FreeCenterResult {
  final List<FreePromotionItem> items;
  final Map<String, String> errors; // siteId -> 错误信息
  final int totalSites;
  final int successSites;

  const FreeCenterResult({
    required this.items,
    required this.errors,
    required this.totalSites,
    required this.successSites,
  });
}

/// 免费中心缓存：进入页面优先展示缓存数据，仅手动刷新时重新抓取。
class FreeCenterCache {
  final List<FreePromotionItem> items;
  final Map<String, String> errors;
  final int totalSites;
  final int successSites;
  final DateTime fetchedAt;

  const FreeCenterCache({
    required this.items,
    required this.errors,
    required this.totalSites,
    required this.successSites,
    required this.fetchedAt,
  });
}

/// 免费中心服务
///
/// 抓取各站点的当前促销种子：
/// - NexusPHPWeb / Web 型站点：请求带 `spstate=2`（站点端只返回免费种子），一次请求即可；
/// - API 型站点：拉取最新列表第一页后客户端过滤促销条目。
class FreeCenterService {
  static final FreeCenterService _instance = FreeCenterService._internal();
  factory FreeCenterService() => _instance;
  FreeCenterService._internal();

  static FreeCenterService get instance => _instance;
  static final Logger _logger = Logger();

  /// 上次成功抓取的缓存（内存级，跨页面保留；同时落盘，冷启动可读回）。
  FreeCenterCache? _cache;

  FreeCenterCache? get cachedResult => _cache;

  /// 仅用于测试：注入或清空内存缓存，避免测试访问持久化与网络。
  void debugSeedCache(FreeCenterCache? cache) {
    _cache = cache;
  }

  /// 从磁盘加载上次缓存（冷启动后仍可用）。
  ///
  /// 站点配置按 siteId 重新解析；站点已删除的条目直接丢弃。
  Future<FreeCenterCache?> loadPersistedCache() async {
    if (_cache != null) return _cache;
    final raw = await StorageService.instance.loadFreeCenterCache();
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final at = decoded['at'];
      final fetchedAt = at is int
          ? DateTime.fromMillisecondsSinceEpoch(at)
          : DateTime.now();
      final sites = await StorageService.instance.loadSiteConfigs(
        includeApiKeys: true,
      );
      final siteById = {for (final s in sites) s.id: s};
      final items = <FreePromotionItem>[];
      final rawItems = decoded['items'];
      if (rawItems is List) {
        for (final entry in rawItems) {
          if (entry is! Map) continue;
          final siteId = entry['siteId'];
          final torrentJson = entry['t'];
          final site = siteById[siteId];
          if (siteId is! String || torrentJson is! Map || site == null) {
            continue;
          }
          final torrent = _torrentFromJson(
            torrentJson.cast<String, dynamic>(),
          );
          if (torrent == null) continue;
          items.add(
            FreePromotionItem(
              torrent: torrent,
              siteName: (entry['name'] as String?) ?? site.name,
              siteId: siteId,
              siteConfig: site,
            ),
          );
        }
      }
      final errors = <String, String>{};
      final rawErrors = decoded['errors'];
      if (rawErrors is Map) {
        rawErrors.forEach((k, v) {
          if (k is String) errors[k] = '$v';
        });
      }
      final cache = FreeCenterCache(
        items: items,
        errors: errors,
        totalSites: decoded['total'] is int
            ? decoded['total'] as int
            : items.length,
        successSites: decoded['ok'] is int
            ? decoded['ok'] as int
            : items.length,
        fetchedAt: fetchedAt,
      );
      _cache = cache;
      return cache;
    } catch (e) {
      _logger.w('免费中心: 读取缓存失败: $e');
      return null;
    }
  }

  Future<void> _persistCache(FreeCenterCache cache) async {
    try {
      final payload = {
        'v': 1,
        'at': cache.fetchedAt.millisecondsSinceEpoch,
        'total': cache.totalSites,
        'ok': cache.successSites,
        'errors': cache.errors,
        'items': [
          for (final item in cache.items)
            {
              'siteId': item.siteId,
              'name': item.siteName,
              't': _torrentToJson(item.torrent),
            },
        ],
      };
      await StorageService.instance.saveFreeCenterCache(jsonEncode(payload));
    } catch (e) {
      _logger.w('免费中心: 写入缓存失败: $e');
    }
  }

  Map<String, dynamic> _torrentToJson(TorrentItem t) => {
    'id': t.id,
    'name': t.name,
    'descr': t.smallDescr,
    'disc': t.discount.name,
    'discEnd': t.discountEndTime?.millisecondsSinceEpoch,
    'dl': t.downloadUrl,
    'detail': t.detailUrl,
    'desc': t.description,
    'seed': t.seeders,
    'leech': t.leechers,
    'size': t.sizeBytes,
    'imgs': t.imageList,
    'cover': t.cover,
    'created': t.createdDate.millisecondsSinceEpoch,
    'db': t.doubanRating,
    'imdb': t.imdbRating,
    'top': t.isTop,
    'tags': [for (final tag in t.tags) tag.name],
    'comments': t.comments,
    'coll': t.collection,
  };

  TorrentItem? _torrentFromJson(Map<String, dynamic> j) {
    try {
      int asInt(Object? v, [int fallback = 0]) {
        if (v is int) return v;
        if (v is num) return v.toInt();
        if (v is String) return int.tryParse(v) ?? fallback;
        return fallback;
      }

      String? asStr(Object? v) => v is String ? v : null;

      var discount = DiscountType.normal;
      final discName = asStr(j['disc']);
      if (discName != null) {
        for (final d in DiscountType.values) {
          if (d.name == discName) {
            discount = d;
            break;
          }
        }
      }

      final tags = <TagType>[];
      final rawTags = j['tags'];
      if (rawTags is List) {
        for (final n in rawTags) {
          for (final tag in TagType.values) {
            if (tag.name == n) {
              tags.add(tag);
              break;
            }
          }
        }
      }

      final imgs = <String>[];
      final rawImgs = j['imgs'];
      if (rawImgs is List) {
        for (final s in rawImgs) {
          if (s is String) imgs.add(s);
        }
      }

      final createdMs = j['created'];
      final discEndMs = j['discEnd'];
      return TorrentItem(
        id: asStr(j['id']) ?? '',
        name: asStr(j['name']) ?? '',
        smallDescr: asStr(j['descr']) ?? '',
        discount: discount,
        discountEndTime: discEndMs == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(asInt(discEndMs)),
        downloadUrl: asStr(j['dl']),
        detailUrl: asStr(j['detail']),
        description: asStr(j['desc']),
        seeders: asInt(j['seed']),
        leechers: asInt(j['leech']),
        sizeBytes: FormatUtil.parseSizeToBytes(j['size']) ?? 0,
        createdDate: createdMs == null
            ? DateTime.now()
            : DateTime.fromMillisecondsSinceEpoch(asInt(createdMs)),
        imageList: imgs,
        cover: asStr(j['cover']) ?? '',
        doubanRating: asStr(j['db']) ?? 'N/A',
        imdbRating: asStr(j['imdb']) ?? 'N/A',
        isTop: j['top'] == true,
        tags: tags,
        comments: asInt(j['comments']),
        collection: j['coll'] == true,
      );
    } catch (e) {
      _logger.w('免费中心: 解析缓存条目失败: $e');
      return null;
    }
  }

  /// 站点端促销过滤参数（NexusPHP spstate=2 表示免费）。
  static const String _nexusWebFreeParamKey = 'spstate';
  static const String _nexusWebFreeParamValue = '2';

  /// 是否对该站点类型走站点端促销过滤。
  static bool _supportsServerSideFreeFilter(SiteType type) =>
      type == SiteType.nexusphpweb || type == SiteType.web;

  Future<FreeCenterResult> fetchPromotions({
    required Function(FreeCenterProgress) onProgress,
    AggregateSearchCancelToken? cancelToken,
    int perSiteLimit = 50,
  }) async {
    final settings = await StorageService.instance
        .loadAggregateSearchSettings();
    // 促销扫描是对不同站点的独立请求，比逐条搜索更能吃并发：
    // 下限 4、上限 8，尊重用户配置但避免默认 3 线程把整页扫描拖得太慢。
    final userThreads = settings.searchThreads;
    final maxConcurrency = userThreads < 4
        ? 4
        : (userThreads > 8 ? 8 : userThreads);

    final allSites = await StorageService.instance.loadSiteConfigs(
      includeApiKeys: true,
    );
    final targetSites = allSites
        .where(
          (site) =>
              site.isActive &&
              site.features.supportTorrentSearch &&
              site.features.supportTorrentBrowse,
        )
        .toList();

    final progress = FreeCenterProgress(
      totalSites: targetSites.length,
      completedSites: 0,
    );
    onProgress(progress);

    if (targetSites.isEmpty) {
      return const FreeCenterResult(
        items: [],
        errors: {},
        totalSites: 0,
        successSites: 0,
      );
    }

    final completer = Completer<FreeCenterResult>();
    final results = <FreePromotionItem>[];
    final errors = <String, String>{};
    var completedSites = 0;
    var activeTasks = 0;
    var siteIndex = 0;
    var completed = false;

    void finish({required bool complete}) {
      completed = true;
      if (completer.isCompleted) return;
      final snapshot = List<FreePromotionItem>.of(results);
      final errorSnapshot = Map<String, String>.of(errors);
      final successSites = completedSites - errors.length;
      // 只有完整跑完（含个别站点失败）才更新缓存；
      // 手动取消的部分结果不覆盖上次完整数据。
      if (complete) {
        final cache = FreeCenterCache(
          items: snapshot,
          errors: errorSnapshot,
          totalSites: targetSites.length,
          successSites: successSites,
          fetchedAt: DateTime.now(),
        );
        _cache = cache;
        unawaited(_persistCache(cache));
      }
      onProgress(
        FreeCenterProgress(
          totalSites: targetSites.length,
          completedSites: completedSites,
          isCompleted: true,
        ),
      );
      completer.complete(
        FreeCenterResult(
          items: snapshot,
          errors: errors,
          totalSites: targetSites.length,
          successSites: successSites,
        ),
      );
    }

    void completeIfDone() {
      if (completed) return;
      if (completedSites < targetSites.length) return;
      finish(complete: true);
    }

    void handleSiteResult(SiteConfig site, SearchResult<List<TorrentItem>> r) {
      if (completed) return;
      completedSites++;
      activeTasks--;

      if (r.isSuccess) {
        final promos = r.data!
            .where(
              (t) => FreePromotionFilter.keep(
                t,
                onlyFree: _supportsServerSideFreeFilter(site.siteType),
              ),
            )
            .toList();
        results.addAll(
          promos.map(
            (t) => FreePromotionItem(
              torrent: t,
              siteName: site.name,
              siteId: site.id,
              siteConfig: site,
            ),
          ),
        );
      } else {
        errors[site.id] = r.error ?? '抓取失败';
      }

      if (cancelToken?.isCancelled == true) {
        finish(complete: false);
        return;
      }

      completeIfDone();
    }

    void startNext() {
      if (completed || cancelToken?.isCancelled == true) {
        if (cancelToken?.isCancelled == true && !completed) {
          finish(complete: false);
        }
        return;
      }
      while (activeTasks < maxConcurrency && siteIndex < targetSites.length) {
        final site = targetSites[siteIndex++];
        activeTasks++;
        _fetchSingleSite(site, perSiteLimit)
            .then((r) {
              handleSiteResult(site, r);
              startNext();
            })
            .catchError((Object e) {
              _logger.w('免费中心: 站点 ${site.name} 抓取异常: $e');
              handleSiteResult(site, SearchResult.error(e.toString()));
              startNext();
            });
      }
      completeIfDone();
    }

    startNext();
    return completer.future;
  }

  Future<SearchResult<List<TorrentItem>>> _fetchSingleSite(
    SiteConfig site,
    int perSiteLimit,
  ) async {
    try {
      Map<String, dynamic>? additionalParams;
      if (_supportsServerSideFreeFilter(site.siteType)) {
        additionalParams = {_nexusWebFreeParamKey: _nexusWebFreeParamValue};
      }
      final result = await ApiService.instance.searchTorrentsWithSite(
        siteConfig: site,
        keyword: null,
        pageNumber: 1,
        pageSize: perSiteLimit,
        additionalParams: additionalParams,
      );
      return SearchResult.success(result.items);
    } catch (e) {
      return SearchResult.error(e.toString());
    }
  }
}
