import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../models/app_models.dart';
import 'api/api_service.dart';
import 'storage/storage_service.dart';

/// 列表封面惰性解析。
///
/// 部分站点（如 U2、hdarea）的种子列表页本身不返回海报，只能逐条打开详情页，
/// 从简介里取第一张图作为封面。为控制对站点的请求压力：
/// - 只有站点配置显式开了 `features.lazyCover` 才补抓，不按站点类型一刀切；
/// - 仅在列表项真正渲染时触发（懒加载），不在搜索完成时批量抓取；
/// - 全局最多 2 个并发请求；
/// - 结果（含“确认无封面”）做内存缓存，成功结果持久化到本地；
/// - 网络失败做 10 分钟负缓存，避免滚动时反复重试。
class TorrentCoverService {
  TorrentCoverService._();

  static final TorrentCoverService instance = TorrentCoverService._();

  static const int _maxConcurrent = 2;

  /// 与 nexusphp_web_adapter 注释中的全局并发槽数量保持一致。
  @visibleForTesting
  static int get maxConcurrent => _maxConcurrent;
  static const int _maxCacheEntries = 4000;

  /// 解析失败（网络错误、被限流）后的冷却时间，到期后允许重试。
  static const Duration failureRetryDelay = Duration(minutes: 10);

  final Map<String, String> _cache = <String, String>{};
  final Set<String> _missing = <String>{};
  final Map<String, DateTime> _failedAt = <String, DateTime>{};
  final Map<String, Future<String?>> _inFlight = <String, Future<String?>>{};

  /// 测试钩子：替换「打开详情页取封面」的实际调用，避免单测真的联网。
  @visibleForTesting
  Future<String?> Function(SiteConfig site, TorrentItem item)? debugFetchCover;

  Future<void>? _loadFuture;
  Future<void> _persistChain = Future<void>.value();
  bool _dirty = false;

  int _active = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  /// 判断站点是否支持「抓详情页首图」方式补封面。
  ///
  /// 完全由站点配置决定（`features.lazyCover`）：逐条打开详情页对站点是有压力
  /// 的请求，只有确认列表页缺海报、且站点可接受这种访问方式的站点才开启。
  /// 具体某一条要不要抓，由调用方按「列表行自带 cover 是否为空」决定
  /// （见 TorrentListItem._canResolveLazy）。
  static bool siteSupportsLazyCover(SiteConfig? site) {
    if (site == null) return false;
    if (!site.features.lazyCover) return false;
    // API 型站点没有可解析的详情页 HTML。
    if (site.siteType != SiteType.nexusphpweb && site.siteType != SiteType.web) {
      return false;
    }
    // 打不开详情页就没法补抓。
    if (!site.features.supportTorrentDetail) return false;
    return true;
  }

  /// 失败记录是否仍在冷却期内。抽成静态方法便于单测。
  @visibleForTesting
  static bool isFailureCoolingDown(DateTime failedAt, DateTime now) =>
      now.difference(failedAt) < failureRetryDelay;

  bool _isCoolingDown(String key) {
    final failedAt = _failedAt[key];
    if (failedAt == null) return false;
    if (isFailureCoolingDown(failedAt, DateTime.now())) return true;
    _failedAt.remove(key);
    return false;
  }

  void _recordFailure(String key) {
    if (_failedAt.length >= _maxCacheEntries) {
      final now = DateTime.now();
      _failedAt.removeWhere((_, at) => !isFailureCoolingDown(at, now));
      if (_failedAt.length >= _maxCacheEntries) _failedAt.clear();
    }
    _failedAt[key] = DateTime.now();
  }

  // v4：U2 等站点此前缓存的封面 URL 多为失效外链，升级命名空间强制重新解析。
  static String _keyFor(SiteConfig site, TorrentItem item) =>
      'v4:${site.id}:${item.id}';

  /// 同步读取已缓存的封面地址（未缓存返回 null）。
  String? cachedCover(SiteConfig site, TorrentItem item) =>
      _cache[_keyFor(site, item)];

  /// 惰性解析封面；无封面或失败时返回 null。
  Future<String?> resolve(SiteConfig site, TorrentItem item) {
    final key = _keyFor(site, item);
    final cached = _cache[key];
    if (cached != null) return Future<String?>.value(cached);
    if (_missing.contains(key)) return Future<String?>.value(null);
    if (_isCoolingDown(key)) return Future<String?>.value(null);

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _resolveInternal(site, item, key);
    _inFlight[key] = future;
    return future.whenComplete(() => _inFlight.remove(key));
  }

  Future<String?> _resolveInternal(
    SiteConfig site,
    TorrentItem item,
    String key,
  ) async {
    await _ensureLoaded();
    final cached = _cache[key];
    if (cached != null) return cached;
    if (_missing.contains(key)) return null;
    if (_isCoolingDown(key)) return null;

    await _acquire();
    try {
      final url = debugFetchCover != null
          ? await debugFetchCover!(site, item)
          : await (await ApiService.instance.getAdapter(site))
                .fetchTorrentCover(item.id, anidbId: item.anidbId);
      if (url == null || url.isEmpty) {
        _missing.add(key);
        return null;
      }
      _cache[key] = url;
      _failedAt.remove(key);
      if (_cache.length > _maxCacheEntries) {
        final overflow = _cache.length - _maxCacheEntries;
        for (final staleKey in _cache.keys.take(overflow).toList()) {
          _cache.remove(staleKey);
        }
      }
      _dirty = true;
      _schedulePersist();
      return url;
    } catch (_) {
      // 网络失败/限流：写带 TTL 的负缓存，别写永久 _missing，
      // 否则站点恢复后这批种子在本进程内再也没有封面。
      _recordFailure(key);
      return null;
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_active < _maxConcurrent) {
      _active++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.add(completer);
    return completer.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeAt(0);
      next.complete();
    } else {
      _active--;
    }
  }

  Future<void> _ensureLoaded() {
    return _loadFuture ??= () async {
      try {
        final encoded = await StorageService.instance.loadTorrentCoverCache();
        if (encoded == null) return;
        final decoded = jsonDecode(encoded);
        if (decoded is Map) {
          decoded.forEach((key, value) {
            if (value is String && value.isNotEmpty) {
              _cache[key.toString()] = value;
            }
          });
        }
      } catch (_) {
        // 缓存损坏时忽略，重新解析即可。
      }
    }();
  }

  void _schedulePersist() {
    _persistChain = _persistChain.then((_) async {
      if (!_dirty) return;
      _dirty = false;
      try {
        await StorageService.instance.saveTorrentCoverCache(
          jsonEncode(_cache),
        );
      } catch (_) {
        _dirty = true;
      }
    });
  }
}