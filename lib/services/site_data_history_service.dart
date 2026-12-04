import 'package:logger/logger.dart';

import '../models/app_models.dart';
import 'storage/storage_service.dart';

/// 单个站点的数据快照点。
class SiteDataPoint {
  final DateTime time;
  final int uploadedBytes;
  final int downloadedBytes;
  final double bonus;
  final double shareRate;
  final int? seedingSizeBytes;

  const SiteDataPoint({
    required this.time,
    required this.uploadedBytes,
    required this.downloadedBytes,
    required this.bonus,
    required this.shareRate,
    this.seedingSizeBytes,
  });

  Map<String, dynamic> toJson() => {
    't': time.millisecondsSinceEpoch,
    'u': uploadedBytes,
    'd': downloadedBytes,
    'b': bonus,
    'r': shareRate,
    if (seedingSizeBytes != null) 's': seedingSizeBytes,
  };

  factory SiteDataPoint.fromJson(Map<String, dynamic> json) {
    int parseInt(Object? v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v) ?? 0;
      return 0;
    }

    double parseDouble(Object? v) {
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v) ?? 0.0;
      return 0.0;
    }

    return SiteDataPoint(
      time: DateTime.fromMillisecondsSinceEpoch(parseInt(json['t'])),
      uploadedBytes: parseInt(json['u']),
      downloadedBytes: parseInt(json['d']),
      bonus: parseDouble(json['b']),
      shareRate: parseDouble(json['r']),
      seedingSizeBytes: json['s'] == null ? null : parseInt(json['s']),
    );
  }

  /// 从用户资料构造快照点。
  factory SiteDataPoint.fromProfile(MemberProfile profile, {DateTime? at}) =>
      SiteDataPoint(
        time: at ?? DateTime.now(),
        uploadedBytes: profile.uploadedBytes,
        downloadedBytes: profile.downloadedBytes,
        bonus: profile.bonus,
        shareRate: profile.shareRate,
        seedingSizeBytes: profile.seedingSizeBytes,
      );
}

/// 单个站点的历史序列。
class SiteDataSeries {
  final String siteId;
  final List<SiteDataPoint> points;

  const SiteDataSeries({required this.siteId, required this.points});

  SiteDataPoint? get latest => points.isEmpty ? null : points.last;
}

/// 站点数据历史服务。
///
/// 在站点健康检查成功拉到用户资料时记录快照，形成各站
/// 上传量 / 下载量 / 魔力 / 分享率的时间序列，供数据面板画趋势。
/// 序列以紧凑 JSON 存在 SharedPreferences（非敏感数据），每站最多
/// [maxPointsPerSite] 个点；写入节流：距上个快照不足 [minInterval]
/// 时原地更新最后一个点，避免手动刷新刷爆存储。
class SiteDataHistoryService {
  SiteDataHistoryService._();

  static final SiteDataHistoryService instance = SiteDataHistoryService._();
  static final Logger _logger = Logger();

  static const int maxPointsPerSite = 90;
  static const Duration minInterval = Duration(minutes: 30);

  /// 记录（或节流更新）一个站点快照。失败不影响调用方。
  Future<void> recordSnapshot(String siteId, MemberProfile profile) async {
    try {
      final history = await loadAll();
      final points = List<SiteDataPoint>.from(
        history[siteId]?.points ?? const <SiteDataPoint>[],
      );
      final now = DateTime.now();
      final point = SiteDataPoint.fromProfile(profile, at: now);

      if (points.isNotEmpty && now.difference(points.last.time) < minInterval) {
        points[points.length - 1] = point;
      } else {
        points.add(point);
        if (points.length > maxPointsPerSite) {
          points.removeRange(0, points.length - maxPointsPerSite);
        }
      }

      await _save(siteId, points);
    } catch (e) {
      _logger.w('SiteDataHistoryService: 记录快照失败 site=$siteId: $e');
    }
  }

  /// 批量记录多个站点的快照：只读一次、只写一次。
  ///
  /// 逐站调用 [recordSnapshot] 会对同一个 prefs 键并发写入，后写的覆盖先写的，
  /// 既丢站点又会触发写后回读校验失败（表现为「无法读取安全存储」），故刷新
  /// 完成后统一走这里。
  Future<void> recordSnapshots(Map<String, MemberProfile> profiles) async {
    if (profiles.isEmpty) return;
    try {
      final history = await loadAll();
      final now = DateTime.now();
      for (final entry in profiles.entries) {
        final points = List<SiteDataPoint>.from(
          history[entry.key]?.points ?? const <SiteDataPoint>[],
        );
        final point = SiteDataPoint.fromProfile(entry.value, at: now);
        if (points.isNotEmpty &&
            now.difference(points.last.time) < minInterval) {
          points[points.length - 1] = point;
        } else {
          points.add(point);
          if (points.length > maxPointsPerSite) {
            points.removeRange(0, points.length - maxPointsPerSite);
          }
        }
        history[entry.key] = SiteDataSeries(siteId: entry.key, points: points);
      }
      await _saveAll(history);
    } catch (e) {
      _logger.w('SiteDataHistoryService: 批量记录快照失败: $e');
    }
  }

  /// 读取全部历史。
  Future<Map<String, SiteDataSeries>> loadAll() async {
    final raw = await StorageService.instance.loadSiteDataHistory();
    final result = <String, SiteDataSeries>{};
    raw.forEach((siteId, pointsJson) {
      if (pointsJson is! List) return;
      final points = <SiteDataPoint>[];
      for (final p in pointsJson) {
        if (p is Map) {
          try {
            points.add(SiteDataPoint.fromJson(p.cast<String, dynamic>()));
          } catch (_) {
            // 忽略单个损坏点
          }
        }
      }
      if (points.isNotEmpty) {
        points.sort((a, b) => a.time.compareTo(b.time));
        result[siteId] = SiteDataSeries(siteId: siteId, points: points);
      }
    });
    return result;
  }

  /// 清空全部历史（设置里可能用到）。
  Future<void> clearAll() => StorageService.instance.saveSiteDataHistory({});

  Future<void> _saveAll(Map<String, SiteDataSeries> history) async {
    final raw = <String, dynamic>{
      for (final entry in history.entries)
        entry.key: entry.value.points.map((p) => p.toJson()).toList(),
    };
    await StorageService.instance.saveSiteDataHistory(raw);
  }

  Future<void> _save(String siteId, List<SiteDataPoint> points) async {
    final raw = await StorageService.instance.loadSiteDataHistory();
    raw[siteId] = points.map((p) => p.toJson()).toList();
    await StorageService.instance.saveSiteDataHistory(raw);
  }
}
