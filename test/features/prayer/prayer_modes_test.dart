import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  final now = DateTime(2026, 12, 18, 4);

  test('three modes are exact per prayer, including Fajr voice', () {
    final settings = PrayerSettings(
      fridayReminder: false,
      notifyModes: {
        Prayer.fajr: PrayerNotifyMode.adhan,
        Prayer.dhuhr: PrayerNotifyMode.notification,
        Prayer.asr: PrayerNotifyMode.silent,
        Prayer.maghrib: PrayerNotifyMode.notification,
        Prayer.isha: PrayerNotifyMode.silent,
      },
      bellEnabled: {for (final p in Prayer.values) p: true},
    );
    final plan = planAdhanNotifications(settings, now);
    final adhan = plan.where((o) => o.kind == AdhanEventKind.adhan);
    expect(adhan.where((o) => o.prayer == Prayer.asr), isEmpty);
    expect(adhan.where((o) => o.prayer == Prayer.isha), isEmpty);
    final fajr = adhan.firstWhere((o) => o.prayer == Prayer.fajr);
    expect(fajr.fullScreen, isTrue);
    expect(fajr.voiceId, 'fajr');
    final dhuhr = adhan.firstWhere((o) => o.prayer == Prayer.dhuhr);
    expect(dhuhr.mode, PrayerNotifyMode.notification);
    expect(dhuhr.fullScreen, isFalse);
    expect(dhuhr.voiceId, 'makkah');
    expect(
      adhan
          .where((o) => o.prayer == Prayer.maghrib)
          .every((o) => !o.fullScreen),
      isTrue,
    );
  });

  test('a Fajr notification-only mode never opens the full-screen adhan', () {
    final settings = PrayerSettings(
      fridayReminder: false,
      notifyModes: {
        for (final p in obligatoryPrayers) p: PrayerNotifyMode.notification,
      },
    );
    final plan = planAdhanNotifications(settings, now);
    expect(plan.every((o) => !o.fullScreen), isTrue);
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

  test('mode labels are أذان / تنبيه / بدون', () {
    expect(PrayerNotifyMode.adhan.arabic, 'أذان');
    expect(PrayerNotifyMode.notification.arabic, 'تنبيه');
    expect(PrayerNotifyMode.silent.arabic, 'بدون');
  });

  test('icon tap cycles أذان -> تنبيه -> بدون -> أذان', () {
    expect(
      nextPrayerNotifyMode(PrayerNotifyMode.adhan),
      PrayerNotifyMode.notification,
    );
    expect(
      nextPrayerNotifyMode(PrayerNotifyMode.notification),
      PrayerNotifyMode.silent,
    );
    expect(
      nextPrayerNotifyMode(PrayerNotifyMode.silent),
      PrayerNotifyMode.adhan,
    );
  });
}
