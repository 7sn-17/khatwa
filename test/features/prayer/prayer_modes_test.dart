import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  final now = DateTime(2026, 12, 18, 4);

  test('only notification and silent modes remain', () {
    expect(PrayerNotifyMode.values, [
      PrayerNotifyMode.notification,
      PrayerNotifyMode.silent,
    ]);
    expect(PrayerNotifyMode.notification.arabic, 'تنبيه');
    expect(PrayerNotifyMode.silent.arabic, 'بدون');
  });

  test('notification mode schedules a regular prayer notification', () {
    final settings = PrayerSettings(
      fridayReminder: false,
      notifyModes: {
        Prayer.fajr: PrayerNotifyMode.notification,
        Prayer.dhuhr: PrayerNotifyMode.silent,
        Prayer.asr: PrayerNotifyMode.notification,
        Prayer.maghrib: PrayerNotifyMode.silent,
        Prayer.isha: PrayerNotifyMode.silent,
      },
    );
    final plan = planAdhanNotifications(settings, now);
    final prayers = plan
        .where((o) => o.kind == AdhanEventKind.adhan)
        .map((o) => o.prayer)
        .toSet();
    expect(prayers, {Prayer.fajr, Prayer.asr});
  });

  test('per-prayer iqama is scheduled only where configured', () {
    final settings = PrayerSettings(
      fridayReminder: false,
      iqamaMinutes: const {Prayer.fajr: 20, Prayer.isha: 15},
    );
    final plan = planAdhanNotifications(settings, now);
    final iqama = plan.where((o) => o.kind == AdhanEventKind.iqama).toList();
    expect(iqama.map((o) => o.prayer).toSet(), {Prayer.fajr, Prayer.isha});
    final fajrAdhan = plan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    final fajrIqama = iqama.firstWhere((o) => o.prayer == Prayer.fajr);
    expect(fajrIqama.at.difference(fajrAdhan.at), const Duration(minutes: 20));
  });

  test('icon tap toggles notification <-> silent', () {
    expect(
      nextPrayerNotifyMode(PrayerNotifyMode.notification),
      PrayerNotifyMode.silent,
    );
    expect(
      nextPrayerNotifyMode(PrayerNotifyMode.silent),
      PrayerNotifyMode.notification,
    );
  });
}
