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

  /// 持久化封面缓存的最长保留时间，过期条目在读写时清理。
  static const Duration cacheEntryTtl = Duration(days: 30);
  static const int _persistedFormatVersion = 2;

  @visibleForTesting
  static int get maxCacheEntries => _maxCacheEntries;

  /// 解析失败（网络错误、被限流）后的冷却时间，到期后允许重试。
  static const Duration failureRetryDelay = Duration(minutes: 10);

  final Map<String, String> _cache = <String, String>{};
  final Map<String, DateTime> _cacheTimestamps = <String, DateTime>{};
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
      _cacheTimestamps[key] = DateTime.now();
      _failedAt.remove(key);
      _trimCache();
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

  /// 清理过期条目并保证内存缓存不超过上限（保留最近写入的条目）。
  void _trimCache({DateTime? now}) {
    final cutoff = (now ?? DateTime.now()).subtract(cacheEntryTtl);
    _cacheTimestamps.removeWhere((key, ts) {
      final expired = ts.isBefore(cutoff) || !_cache.containsKey(key);
      if (expired) _cache.remove(key);
      return expired;
    });
    if (_cache.length <= _maxCacheEntries) return;

    final ordered = _cache.keys.toList()
      ..sort((a, b) {
        final ta = _cacheTimestamps[a] ?? DateTime.fromMillisecondsSinceEpoch(0);
        final tb = _cacheTimestamps[b] ?? DateTime.fromMillisecondsSinceEpoch(0);
        return ta.compareTo(tb);
      });
    final overflow = _cache.length - _maxCacheEntries;
    for (final staleKey in ordered.take(overflow)) {
      _cache.remove(staleKey);
      _cacheTimestamps.remove(staleKey);
    }
  }

  String _serializePersistedCache() {
    final now = DateTime.now();
    _trimCache(now: now);
    return jsonEncode({
      'v': _persistedFormatVersion,
      'entries': {
        for (final entry in _cache.entries)
          entry.key: {
            'url': entry.value,
            'ts': (_cacheTimestamps[entry.key] ?? now).millisecondsSinceEpoch,
          },
      },
    });
  }

  Future<void> _ensureLoaded() {
    return _loadFuture ??= () async {
      try {
        final encoded = await StorageService.instance.loadTorrentCoverCache();
        if (encoded == null) return;
        final decoded = jsonDecode(encoded);
        if (decoded is! Map) return;

        final now = DateTime.now();
        var migrated = false;
        final rawEntries =
            decoded['v'] == _persistedFormatVersion &&
                decoded['entries'] is Map
            ? decoded['entries'] as Map
            : decoded;
        final loaded = <String, (String, DateTime)>{};
        rawEntries.forEach((key, value) {
          if (value is String && value.isNotEmpty) {
            // 旧版明文 Map<String,String> 格式：兼容读取并迁移到带时间戳的新格式。
            loaded[key.toString()] = (value, now);
            migrated = true;
            return;
          }
          if (value is Map && value['url'] is String) {
            final url = value['url'] as String;
            if (url.isEmpty) return;
            final rawTs = value['ts'];
            final ts = rawTs is num
                ? DateTime.fromMillisecondsSinceEpoch(rawTs.toInt())
                : now;
            if (now.difference(ts) > cacheEntryTtl) {
              migrated = true;
              return;
            }
            loaded[key.toString()] = (url, ts);
          }
        });

        var entries = loaded.entries.toList();
        if (entries.length > _maxCacheEntries) {
          entries.sort((a, b) => b.value.$2.compareTo(a.value.$2));
          entries = entries.take(_maxCacheEntries).toList();
          migrated = true;
        }
        for (final entry in entries) {
          _cache[entry.key] = entry.value.$1;
          _cacheTimestamps[entry.key] = entry.value.$2;
        }
        if (migrated) {
          _dirty = true;
          _schedulePersist();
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
          _serializePersistedCache(),
        );
      } catch (_) {
        _dirty = true;
      }
    });
  }

  @visibleForTesting
  Future<void> flushPersistForTest() => _persistChain;

  @visibleForTesting
  void resetForTest() {
    _cache.clear();
    _cacheTimestamps.clear();
    _missing.clear();
    _failedAt.clear();
    _inFlight.clear();
    _loadFuture = null;
    _persistChain = Future<void>.value();
    _dirty = false;
    debugFetchCover = null;
  }
}