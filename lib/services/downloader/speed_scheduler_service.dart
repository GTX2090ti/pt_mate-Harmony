import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'downloader_capabilities.dart';
import 'downloader_config.dart';
import 'downloader_models.dart';
import 'downloader_service.dart';
import '../storage/storage_service.dart';

/// 限速调度器
///
/// 按时间段规则自动切换全局下载/上传限速，支持任何具备 speedLimits 能力的下载器。
/// 本地实现（不依赖下载器原生 scheduler），规则存储于 SharedPreferences。
class SpeedSchedulerService {
  SpeedSchedulerService._();

  static final SpeedSchedulerService instance = SpeedSchedulerService._();

  static const String _prefsKey = 'downloader.speedSchedule.v1';
  static const String _enabledKey = 'downloader.speedScheduleEnabled.v1';
  static const String _lastAppliedKey = 'downloader.speedScheduleLastApplied.v1';

  /// 恢复限速时下发的哨兵规则：-1 表示不限速。
  static const SpeedScheduleEntry _unlimitedEntry = SpeedScheduleEntry(
    dayOfWeek: 1,
    startMinuteOfDay: 0,
    endMinuteOfDay: 0,
    dlLimitKib: -1,
    upLimitKib: -1,
  );

  Timer? _timer;
  bool _running = false;
  bool _ticking = false;
  SpeedScheduleEntry? _lastApplied;
  bool _lastAppliedLoaded = false;

  // 最近一次应用的规则（供 UI 展示）
  SpeedScheduleEntry? lastAppliedEntry;
  DateTime? lastAppliedAt;

  /// 读取调度规则
  Future<List<SpeedScheduleEntry>> loadSchedule() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = (jsonDecode(raw) as List)
          .map((e) => SpeedScheduleEntry.fromJson(e as Map<String, dynamic>))
          .toList();
      return list;
    } catch (_) {
      return [];
    }
  }

  /// 保存调度规则
  Future<void> saveSchedule(List<SpeedScheduleEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefsKey,
      jsonEncode(entries.map((e) => e.toJson()).toList()),
    );
  }

  /// 读取上次下发的限速。重启后内存里的 _lastApplied 会丢失，
  /// 只靠它判断「是否需要还原」会让夜间限速在重启后永久卡住。
  Future<SpeedScheduleEntry?> _loadPersistedLastApplied() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastAppliedKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return SpeedScheduleEntry.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistLastApplied(SpeedScheduleEntry entry) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_lastAppliedKey, jsonEncode(entry.toJson()));
  }

  @visibleForTesting
  Future<void> saveLastAppliedForTest(SpeedScheduleEntry entry) =>
      _persistLastApplied(entry);

  @visibleForTesting
  Future<SpeedScheduleEntry?> loadLastAppliedForTest() =>
      _loadPersistedLastApplied();

  /// 调度开关
  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_enabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_enabledKey, enabled);
  }

  /// 启动调度（应用启动时调用）
  void start() {
    if (_running) return;
    _running = true;
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(_tick());
    });
    unawaited(_tick());
  }

  void stop() {
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  /// 根据当前命中规则与上次已应用的规则，算出本次要下发的限速。
  ///
  /// 返回 null 表示无需请求下载器：
  /// - 当前规则与上次相同（避免每 30 秒重复写配置）；
  /// - 从未应用过规则且当前无规则（不能覆盖用户手动设置的限速）。
  ///
  /// 规则窗口结束后会下发「不限速」(-1)，否则夜间限速会一直保留。
  static SpeedScheduleEntry? resolveTarget({
    required SpeedScheduleEntry? active,
    required SpeedScheduleEntry? lastApplied,
  }) {
    if (active != null) {
      if (lastApplied != null &&
          lastApplied.dlLimitKib == active.dlLimitKib &&
          lastApplied.upLimitKib == active.upLimitKib) {
        return null;
      }
      return active;
    }

    if (lastApplied == null) return null;

    // 调度器曾写入限速，现在已不在窗口内：还原为不限速。
    // 若上次写入的本就是 -1，则无需再发请求。
    if (lastApplied.dlLimitKib <= 0 && lastApplied.upLimitKib <= 0) {
      return null;
    }
    return _unlimitedEntry;
  }

  /// 规则被全部删除后是否需要把限速还原为不限速。
  ///
  /// [_tick] 在 schedule 为空时会提前返回，若不在这里补一次还原，
  /// 用户删光规则后夜间限速会永久留在下载器上。
  static bool shouldRestoreAfterScheduleCleared(
    SpeedScheduleEntry? lastApplied,
  ) {
    if (lastApplied == null) return false;
    return lastApplied.dlLimitKib > 0 || lastApplied.upLimitKib > 0;
  }

  Future<void> _tick() async {
    if (_ticking) return;
    _ticking = true;
    try {
      final enabled = await isEnabled();
      if (!enabled) return;

      final schedule = await loadSchedule();
      // 重启后内存状态为空，先用持久化值兜底，避免限速永久卡住。
      // 只读一次盘：之后 _lastApplied 就是权威值（含「已还原为不限速」）。
      if (!_lastAppliedLoaded) {
        _lastApplied = await _loadPersistedLastApplied();
        _lastAppliedLoaded = true;
      }
      final lastApplied = _lastApplied;
      if (schedule.isEmpty) {
        if (shouldRestoreAfterScheduleCleared(lastApplied)) {
          await _applyUnlimited();
        }
        return;
      }

      // 获取默认下载器
      final now = DateTime.now();
      final weekday = now.weekday; // 1=周一 ... 7=周日
      final minuteOfDay = now.hour * 60 + now.minute;

      // 找到当前生效的规则
      SpeedScheduleEntry? active;
      for (final entry in schedule) {
        if (entry.covers(weekday, minuteOfDay)) {
          active = entry;
          break;
        }
      }

      final target = resolveTarget(active: active, lastApplied: lastApplied);
      if (target == null) return;

      final applied = await _applyLimit(target);
      if (!applied) return;

      _lastApplied = target;
      lastAppliedEntry = target;
      lastAppliedAt = DateTime.now();
      await _persistLastApplied(target);

      if (kDebugMode) {
        debugPrint(
          '⏱ 限速调度应用: DL=${target.dlLimitKib}KiB/s UP=${target.upLimitKib}KiB/s @${now.hour}:${now.minute}',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('⏱ 限速调度失败: $e');
      }
    } finally {
      _ticking = false;
    }
  }

  /// 把限速下发到默认下载器；返回 false 表示当前环境不具备写限速能力。
  Future<bool> _applyLimit(SpeedScheduleEntry target) async {
    final client = await _resolveClient();
    if (client == null) return false;

    await client.setGlobalDownloadLimit(target.dlLimitKib);
    await client.setGlobalUploadLimit(target.upLimitKib);
    return true;
  }

  Future<void> _applyUnlimited() async {
    if (!await _applyLimit(_unlimitedEntry)) return;
    _lastApplied = _unlimitedEntry;
    lastAppliedEntry = _unlimitedEntry;
    lastAppliedAt = DateTime.now();
    await _persistLastApplied(_unlimitedEntry);
  }

  /// 默认下载器客户端；未配置、缺少密码或不支持限速时返回 null。
  Future<TorrentManagementClient?> _resolveClient() async {
    final defId = await StorageService.instance.loadDefaultDownloaderId();
    if (defId == null) return null;
    final configMaps = await StorageService.instance.loadDownloaderConfigs();
    if (configMaps.isEmpty) return null;
    final configMap = configMaps.firstWhere(
      (c) => c['id'] == defId,
      orElse: () => configMaps.first,
    );
    final config = DownloaderConfig.fromJson(configMap);

    final password = await StorageService.instance.loadDownloaderPassword(
      config.id,
    );
    if ((password ?? '').isEmpty) return null;

    final client = DownloaderService.instance.getClient(
      config: config,
      password: password!,
    );
    // 限速调度需要能写全局下载/上传限速：qBittorrent 与 Deluge 都有该能力
    if (client is! TorrentManagementClient ||
        !client.capabilities.has(DownloaderFeature.speedLimits)) {
      return null;
    }
    return client;
  }
}
