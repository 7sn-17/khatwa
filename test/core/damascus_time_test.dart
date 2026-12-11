import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/time/damascus_time.dart';

void main() {
  test('the Damascus wall clock is the UTC instant shifted by three hours', () {
    // 20:00 UTC is 23:00 in Damascus, all year.
    final instant = DateTime.utc(2026, 12, 11, 20);
    expect(DamascusTime.wall(instant), DateTime.utc(2026, 12, 11, 23));
  });

  test(
    'the countdown ends at Damascus midnight, whatever the device is set to',
    () {
      // 20:00 UTC = 23:00 Damascus: one hour of the Damascus day is left.
      final instant = DateTime.utc(2026, 12, 11, 20);
      expect(DamascusTime.untilMidnight(instant), const Duration(hours: 1));
      expect(
        DamascusTime.clock(DamascusTime.untilMidnight(instant)),
        '01:00:00',
      );

      // 21:00 UTC is exactly midnight in Damascus: the day has just turned, so
      // the whole of the new Damascus day is left.
      final turned = DateTime.utc(2026, 12, 11, 21);
      expect(DamascusTime.untilMidnight(turned), const Duration(hours: 24));
      expect(DamascusTime.dayKey(turned), '2026-12-12');
    },
  );

  test('the day key is the Damascus day, not the UTC one', () {
    // 22:30 UTC on the 11th is 01:30 on the 12th in Damascus.
    final instant = DateTime.utc(2026, 12, 11, 22, 30);
    expect(DamascusTime.dayKey(instant), '2026-12-12');
    // 20:00 UTC on the 11th is still the 11th in Damascus.
    expect(DamascusTime.dayKey(DateTime.utc(2026, 12, 11, 20)), '2026-12-11');
  });

  test('a device in another timezone gets the same answer', () {
    // The same absolute instant, expressed with the device's own offset.
    final instant = DateTime.utc(2026, 12, 11, 20);
    final shifted = DateTime.parse('2026-12-11T15:00:00-05:00');
    expect(shifted.isAtSameMomentAs(instant), isTrue);
    expect(
      DamascusTime.untilMidnight(shifted),
      DamascusTime.untilMidnight(instant),
    );
    expect(DamascusTime.dayKey(shifted), DamascusTime.dayKey(instant));
  });

  test('a countdown never runs negative', () {
    // The last second of a Damascus day has exactly one second left.
    expect(
      DamascusTime.untilMidnight(DateTime.utc(2026, 12, 11, 20, 59, 59)),
      const Duration(seconds: 1),
    );
    // The instant *at* midnight is a fresh day, never a zero or negative one.
    expect(
      DamascusTime.untilMidnight(DateTime.utc(2026, 12, 11, 21)),
      const Duration(hours: 24),
    );
    // Even a device clock a hair past the boundary cannot go negative: the
    // helper clamps, and nextMidnight is always ahead by construction.
    expect(
      DamascusTime.untilMidnight(DateTime.utc(2026, 12, 11, 20, 59, 59, 999)),
      const Duration(milliseconds: 1),
    );
  });
}
