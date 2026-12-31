import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';

/// The active Adhkar window clock backed by the member's prayer controller.
///
/// It follows the selected city/GPS location, calculation method and minute
/// adjustments, and reads the wall clock in that location.
AdhkarWindowClock adhkarWindowClockFor(PrayerController controller) =>
    AdhkarWindowClock(
      now: () => prayerWallNow(controller.settings),
      timesFor: (day) {
        final t = controller.timesFor(day);
        return AdhkarPrayerDay(
          fajr: t[Prayer.fajr],
          dhuhr: t[Prayer.dhuhr],
          asr: t[Prayer.asr],
          maghrib: t[Prayer.maghrib],
          isha: t[Prayer.isha],
        );
      },
    );

/// A fixed clock for tests and fallback paths (default Damascus-like times).
AdhkarWindowClock fixedAdhkarWindowClock(
  DateTime now, {
  int fajrHour = 5,
  int fajrMinute = 30,
  int dhuhrHour = 12,
  int dhuhrMinute = 15,
  int asrHour = 15,
  int asrMinute = 20,
  int maghribHour = 17,
  int maghribMinute = 45,
  int ishaHour = 19,
  int ishaMinute = 15,
}) {
  DateTime at(DateTime day, int hour, int minute) =>
      DateTime(day.year, day.month, day.day, hour, minute);
  return AdhkarWindowClock(
    now: () => now,
    timesFor: (day) => AdhkarPrayerDay(
      fajr: at(day, fajrHour, fajrMinute),
      dhuhr: at(day, dhuhrHour, dhuhrMinute),
      asr: at(day, asrHour, asrMinute),
      maghrib: at(day, maghribHour, maghribMinute),
      isha: at(day, ishaHour, ishaMinute),
    ),
  );
}
