import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_models.dart';
import 'package:pt_mate/services/downloader/speed_scheduler_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _night = SpeedScheduleEntry(
  dayOfWeek: 1,
  startMinuteOfDay: 23 * 60,
  endMinuteOfDay: 7 * 60,
  dlLimitKib: 100,
  upLimitKib: 50,
);

void main() {
  group('SpeedSchedulerService.resolveTarget', () {
    test('命中规则且与上次不同时下发规则限速', () {
      final target = SpeedSchedulerService.resolveTarget(
        active: _night,
        lastApplied: null,
      );

      expect(target, isNotNull);
      expect(target!.dlLimitKib, 100);
      expect(target.upLimitKib, 50);
    });

    test('命中规则且与上次相同时不重复下发', () {
      final target = SpeedSchedulerService.resolveTarget(
        active: _night,
        lastApplied: _night,
      );

      expect(target, isNull);
    });

    test('规则窗口结束后恢复不限速', () {
      final target = SpeedSchedulerService.resolveTarget(
        active: null,
        lastApplied: _night,
      );

      expect(target, isNotNull, reason: '调度器自己设过限速，窗口结束必须还原');
      expect(target!.dlLimitKib, -1);
      expect(target.upLimitKib, -1);
    });

    test('从未应用过且当前无规则时什么都不做', () {
      final target = SpeedSchedulerService.resolveTarget(
        active: null,
        lastApplied: null,
      );

      expect(target, isNull, reason: '不能覆盖用户手动设置的限速');
    });

    test('规则限速本身是不限速时，恢复动作等价于无变化', () {
      const unlimited = SpeedScheduleEntry(
        dayOfWeek: 1,
        startMinuteOfDay: 0,
        endMinuteOfDay: 1439,
        dlLimitKib: -1,
        upLimitKib: -1,
      );

      final target = SpeedSchedulerService.resolveTarget(
        active: null,
        lastApplied: unlimited,
      );

      expect(target, isNull);
    });

    test('规则被全部删除时也要还原限速', () {
      // schedule 为空时 _tick 会提前 return，必须由这里判定为「需要还原」。
      expect(
        SpeedSchedulerService.shouldRestoreAfterScheduleCleared(_night),
        isTrue,
      );
      expect(
        SpeedSchedulerService.shouldRestoreAfterScheduleCleared(null),
        isFalse,
      );
      expect(
        SpeedSchedulerService.shouldRestoreAfterScheduleCleared(
          const SpeedScheduleEntry(
            dayOfWeek: 1,
            startMinuteOfDay: 0,
            endMinuteOfDay: 0,
            dlLimitKib: -1,
            upLimitKib: -1,
          ),
        ),
        isFalse,
        reason: '上次写入的就是不限速，无需再发请求',
      );
    });
  });

  group('SpeedSchedulerService 重启后恢复', () {
    test('上次应用的限速会持久化，重启后仍能判断需要还原', () async {
      // _lastApplied 只存在内存里；应用重启后丢失会让限速永久卡住，
      // 因此必须落盘。
      SharedPreferences.setMockInitialValues({});
      await SpeedSchedulerService.instance.saveLastAppliedForTest(_night);

      final restored =
          await SpeedSchedulerService.instance.loadLastAppliedForTest();

      expect(restored, isNotNull);
      expect(restored!.dlLimitKib, 100);
      expect(restored.upLimitKib, 50);

      // 重启后（内存为空）按持久化值判断：窗口外应还原
      expect(
        SpeedSchedulerService.shouldRestoreAfterScheduleCleared(restored),
        isTrue,
      );
    });
  });
}
