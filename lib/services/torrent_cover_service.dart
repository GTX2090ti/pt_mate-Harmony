import 'dart:async';
import 'dart:convert';

import '../models/app_models.dart';
import 'api/api_service.dart';
import 'storage/storage_service.dart';

/// 列表封面惰性解析。
///
/// 部分站点（如 U2）的种子列表页本身不返回海报，只能逐条打开详情页，
/// 从简介里取第一张图作为封面。为控制对站点的请求压力：
/// - 仅在列表项真正渲染时触发（懒加载），不在搜索完成时批量抓取；
/// - 全局最多 2 个并发请求；
/// - 结果（含“确认无封面”）做内存缓存，成功结果持久化到本地；
/// - 同一目标的并发请求合并为一次网络调用。
class TorrentCoverService {
  TorrentCoverService._();

  static final TorrentCoverService instance = TorrentCoverService._();

  static const int _maxConcurrent = 2;
  static const int _maxCacheEntries = 4000;

  final Map<String, String> _cache = <String, String>{};
  final Set<String> _missing = <String>{};
  final Map<String, Future<String?>> _inFlight = <String, Future<String?>>{};

  Future<void>? _loadFuture;
  Future<void> _persistChain = Future<void>.value();
  bool _dirty = false;

  int _active = 0;
  final List<Completer<void>> _waiters = <Completer<void>>[];

  /// 判断站点是否支持「抓详情页首图」方式补封面。
  ///
  /// 通用判定：网页型站点（详情页有可解析的 HTML）、站点开了封面显示、
  /// 并且支持打开种子详情，就允许逐条补抓。具体某一条要不要抓，由调用方
  /// 按「列表行自带 cover 是否为空」决定（见 TorrentListItem._canResolveLazy），
  /// 所以没封面的站点不会在搜索完成时批量打请求。
  static bool siteSupportsLazyCover(SiteConfig? site) {
    if (site == null) return false;
    // API 型站点没有可解析的详情页 HTML。
    if (site.siteType != SiteType.nexusphpweb && site.siteType != SiteType.web) {
      return false;
    }
    // 站点自己没开封面，或打不开详情页，就没必要补抓。
    if (!site.features.showCover) return false;
    if (!site.features.supportTorrentDetail) return false;
    return true;
  }

  // v3：修正 AniDB 信息块误取评分星图的问题后，旧缓存里的失效外链需要重新解析。
  static String _keyFor(SiteConfig site, TorrentItem item) =>
      'v3:${site.id}:${item.id}';

  /// 同步读取已缓存的封面地址（未缓存返回 null）。
  String? cachedCover(SiteConfig site, TorrentItem item) =>
      _cache[_keyFor(site, item)];

  /// 惰性解析封面；无封面或失败时返回 null。
  Future<String?> resolve(SiteConfig site, TorrentItem item) {
    final key = _keyFor(site, item);
    final cached = _cache[key];
    if (cached != null) return Future<String?>.value(cached);
    if (_missing.contains(key)) return Future<String?>.value(null);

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

    await _acquire();
    try {
      final adapter = await ApiService.instance.getAdapter(site);
      final url = await adapter.fetchTorrentCover(
        item.id,
        anidbId: item.anidbId,
      );
      if (url == null || url.isEmpty) {
        _missing.add(key);
        return null;
      }
      _cache[key] = url;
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