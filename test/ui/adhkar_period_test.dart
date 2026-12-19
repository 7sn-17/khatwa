import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_period.dart';

/// The hero's day/night rule, at its four boundaries.
///
/// The functions take `now`, so the boundaries are proven without a clock. The
/// instants below are built in **UTC** and shifted so that the Damascus wall
/// clock (UTC+3, all year) reads the hour named in the test: `damascus(5)` is
/// 05:00 in Damascus.
void main() {
  DateTime damascus(int hour, [int minute = 0]) =>
      DateTime.utc(2026, 12, 16, hour - 3, minute);

  group('isNightNow', () {
    test('day starts at 05:00', () {
      expect(isNightNow(damascus(4, 59)), isTrue);
      expect(isNightNow(damascus(5)), isFalse);
    });

    test('night starts at 18:00', () {
      expect(isNightNow(damascus(17, 59)), isFalse);
      expect(isNightNow(damascus(18)), isTrue);
    });

    test('noon is day and midnight is night', () {
      expect(isNightNow(damascus(12)), isFalse);
      expect(isNightNow(damascus(0)), isTrue);
    });
  });

  group('untilHeroPeriodChange', () {
    test('counts to the next 18:00 during the day', () {
      expect(untilHeroPeriodChange(damascus(6)), const Duration(hours: 12));
      expect(untilHeroPeriodChange(damascus(12)), const Duration(hours: 6));
    });

    test('counts to 05:00 during the night', () {
      expect(untilHeroPeriodChange(damascus(19)), const Duration(hours: 10));
      expect(
        untilHeroPeriodChange(damascus(0, 30)),
        const Duration(hours: 4, minutes: 30),
      );
    });

    test('a boundary moment is a wait, never a zero or negative one', () {
      // Exactly 18:00 belongs to the night, so the next change is 05:00.
      expect(untilHeroPeriodChange(damascus(18)), const Duration(hours: 11));
      expect(untilHeroPeriodChange(damascus(5)), const Duration(hours: 13));
    });

    test('never negative and never longer than a full day period', () {
      for (var hour = 0; hour < 24; hour++) {
        for (final minute in <int>[0, 30, 59]) {
          final left = untilHeroPeriodChange(damascus(hour, minute));
          expect(left.isNegative, isFalse);
          expect(left, lessThanOrEqualTo(const Duration(hours: 13)));
        }
      }
    });
  });
}
