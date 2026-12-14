import 'package:flutter_test/flutter_test.dart';
import 'package:pt_mate/services/downloader/downloader_models.dart';

/// 周一 23:00 -> 07:00，跨天夜间限速
SpeedScheduleEntry _overnight() => const SpeedScheduleEntry(
  dayOfWeek: 1,
  startMinuteOfDay: 23 * 60,
  endMinuteOfDay: 7 * 60,
  dlLimitKib: 100,
  upLimitKib: 50,
);

void main() {
  group('SpeedScheduleEntry.covers', () {
    test('同日时间段正常命中', () {
      const entry = SpeedScheduleEntry(
        dayOfWeek: 3,
        startMinuteOfDay: 9 * 60,
        endMinuteOfDay: 18 * 60,
        dlLimitKib: 100,
        upLimitKib: 50,
      );

      expect(entry.covers(3, 9 * 60), isTrue);
      expect(entry.covers(3, 17 * 60 + 59), isTrue);
      expect(entry.covers(3, 18 * 60), isFalse, reason: '结束时刻不含在内');
      expect(entry.covers(3, 8 * 60 + 59), isFalse);
      expect(entry.covers(4, 12 * 60), isFalse, reason: '不是本周日');
    });

    test('跨天规则在开始当天覆盖午夜前', () {
      final entry = _overnight();

      expect(entry.covers(1, 23 * 60), isTrue);
      expect(entry.covers(1, 23 * 60 + 59), isTrue);
      expect(entry.covers(1, 22 * 60 + 59), isFalse);
    });

    test('跨天规则在次日凌晨仍然命中', () {
      final entry = _overnight();

      expect(entry.covers(2, 0), isTrue, reason: '周二 00:00 仍属于周一 23:00 起的时间段');
      expect(entry.covers(2, 6 * 60 + 59), isTrue);
      expect(entry.covers(2, 7 * 60), isFalse, reason: '07:00 是结束时刻');
      expect(entry.covers(2, 8 * 60), isFalse);
    });

    test('跨天规则不把周日的次日（周一）错算成周日规则', () {
      const sunday = SpeedScheduleEntry(
        dayOfWeek: 7,
        startMinuteOfDay: 23 * 60,
        endMinuteOfDay: 7 * 60,
        dlLimitKib: 100,
        upLimitKib: 50,
      );

      expect(sunday.covers(7, 23 * 60 + 30), isTrue);
      expect(sunday.covers(1, 3 * 60), isTrue, reason: '周一凌晨属于周日跨天段');
      expect(sunday.covers(2, 3 * 60), isFalse);
    });
  });
}
