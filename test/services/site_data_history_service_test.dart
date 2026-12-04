import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/models/app_models.dart';
import 'package:pt_mate/services/site_data_history_service.dart';
import 'package:pt_mate/services/storage/storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MemberProfile _profile({
  double bonus = 100,
  int uploaded = 1000,
  int downloaded = 500,
  double ratio = 2,
  int? seedingSize,
}) {
  return MemberProfile(
    username: 'user',
    bonus: bonus,
    shareRate: ratio,
    uploadedBytes: uploaded,
    downloadedBytes: downloaded,
    uploadedBytesString: '1 KB',
    downloadedBytesString: '0.5 KB',
    seedingSizeBytes: seedingSize,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    StorageService.instance.resetForTest();
  });

  group('SiteDataPoint', () {
    test('toJson/fromJson 往返一致', () {
      final point = SiteDataPoint(
        time: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        uploadedBytes: 123456789,
        downloadedBytes: 12345,
        bonus: 666.5,
        shareRate: 3.14,
        seedingSizeBytes: 987654321,
      );

      final restored = SiteDataPoint.fromJson(point.toJson());

      expect(restored.time, point.time);
      expect(restored.uploadedBytes, point.uploadedBytes);
      expect(restored.downloadedBytes, point.downloadedBytes);
      expect(restored.bonus, point.bonus);
      expect(restored.shareRate, point.shareRate);
      expect(restored.seedingSizeBytes, point.seedingSizeBytes);
    });

    test('可省略做种体积字段', () {
      final point = SiteDataPoint(
        time: DateTime(2026),
        uploadedBytes: 1,
        downloadedBytes: 2,
        bonus: 3,
        shareRate: 4,
      );
      expect(point.toJson().containsKey('s'), isFalse);
    });

    test('容忍字符串数值', () {
      final restored = SiteDataPoint.fromJson({
        't': DateTime(2026).millisecondsSinceEpoch,
        'u': '100',
        'd': '50',
        'b': '12.5',
        'r': '2.0',
      });
      expect(restored.uploadedBytes, 100);
      expect(restored.downloadedBytes, 50);
      expect(restored.bonus, 12.5);
      expect(restored.shareRate, 2.0);
    });
  });

  group('SiteDataHistoryService.recordSnapshot', () {
    test('首次记录写入一个快照点', () async {
      await SiteDataHistoryService.instance.recordSnapshot(
        'site-a',
        _profile(bonus: 42),
      );

      final history = await SiteDataHistoryService.instance.loadAll();
      final series = history['site-a'];
      expect(series, isNotNull);
      expect(series!.points, hasLength(1));
      expect(series.points.first.bonus, 42);
    });

    test('超过最小间隔时追加新点', () async {
      final service = SiteDataHistoryService.instance;
      await service.recordSnapshot('site-a', _profile(bonus: 1));
      // 手动把已有点改成 2 小时前，绕过节流
      final raw = await StorageService.instance.loadSiteDataHistory();
      final points = raw['site-a'] as List;
      final first = points.first as Map<String, dynamic>;
      first['t'] = DateTime.now()
          .subtract(SiteDataHistoryService.minInterval * 2)
          .millisecondsSinceEpoch;
      await StorageService.instance.saveSiteDataHistory(raw);

      await service.recordSnapshot('site-a', _profile(bonus: 2));

      final history = await service.loadAll();
      expect(history['site-a']!.points, hasLength(2));
      expect(history['site-a']!.points.last.bonus, 2);
    });

    test('最小间隔内原地更新最后一个点，不追加', () async {
      final service = SiteDataHistoryService.instance;
      await service.recordSnapshot('site-a', _profile(bonus: 1));
      await service.recordSnapshot('site-a', _profile(bonus: 2));

      final history = await service.loadAll();
      expect(history['site-a']!.points, hasLength(1));
      expect(history['site-a']!.points.first.bonus, 2);
    });

    test('每个站点的点数上限为 maxPointsPerSite', () async {
      final service = SiteDataHistoryService.instance;
      final now = DateTime.now();
      final oldPoints = <Map<String, dynamic>>[
        for (var i = 0; i < SiteDataHistoryService.maxPointsPerSite; i++)
          SiteDataPoint(
            time: now.subtract(SiteDataHistoryService.minInterval * (i + 2)),
            uploadedBytes: i,
            downloadedBytes: 0,
            bonus: i.toDouble(),
            shareRate: 1,
          ).toJson(),
      ];
      await StorageService.instance.saveSiteDataHistory({'site-a': oldPoints});

      await service.recordSnapshot('site-a', _profile(bonus: 999));

      final history = await service.loadAll();
      final points = history['site-a']!.points;
      expect(points.length, SiteDataHistoryService.maxPointsPerSite);
      // 最早的点被挤出；构造的数据里 i 越大时间越早，
      // 挤出最早点后首点是 i=max-2，最新点是刚记录的
      expect(points.first.bonus, SiteDataHistoryService.maxPointsPerSite - 2);
      expect(points.last.bonus, 999);
    });

    test('不同站点的历史互不影响', () async {
      final service = SiteDataHistoryService.instance;
      await service.recordSnapshot('site-a', _profile(bonus: 1));
      await service.recordSnapshot('site-b', _profile(bonus: 2));

      final history = await service.loadAll();
      expect(history['site-a']!.points.single.bonus, 1);
      expect(history['site-b']!.points.single.bonus, 2);
    });

    test('记录失败不影响调用方（损坏数据不抛出）', () async {
      await StorageService.instance.saveSiteDataHistory({'bad': '不是列表'});

      await SiteDataHistoryService.instance.recordSnapshot(
        'site-a',
        _profile(),
      );

      final history = await SiteDataHistoryService.instance.loadAll();
      expect(history['site-a'], isNotNull);
    });
  });

  group('SiteDataHistoryService.loadAll', () {
    test('空存储返回空 Map', () async {
      final history = await SiteDataHistoryService.instance.loadAll();
      expect(history, isEmpty);
    });

    test('按时间升序返回点', () async {
      final now = DateTime.now();
      await StorageService.instance.saveSiteDataHistory({
        'site-a': [
          SiteDataPoint(
            time: now.subtract(const Duration(hours: 1)),
            uploadedBytes: 1,
            downloadedBytes: 0,
            bonus: 1,
            shareRate: 1,
          ).toJson(),
          SiteDataPoint(
            time: now.subtract(const Duration(hours: 2)),
            uploadedBytes: 2,
            downloadedBytes: 0,
            bonus: 2,
            shareRate: 1,
          ).toJson(),
        ],
      });

      final history = await SiteDataHistoryService.instance.loadAll();
      final points = history['site-a']!.points;
      expect(points.first.uploadedBytes, 2);
      expect(points.last.uploadedBytes, 1);
    });

    test('clearAll 清空全部历史', () async {
      final service = SiteDataHistoryService.instance;
      await service.recordSnapshot('site-a', _profile());
      await service.clearAll();

      final history = await service.loadAll();
      expect(history, isEmpty);
    });
  });
}
