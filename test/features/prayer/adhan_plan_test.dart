import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';

void main() {
  final now = DateTime(2026, 12, 18, 4);

  test('plans at least seven days ahead and never in the past', () {
    final plan = planAdhanNotifications(PrayerSettings(), now, days: 10);
    final days = plan.map((o) => adhanDayKey(o.at)).toSet();
    expect(days.length, greaterThanOrEqualTo(7));
    expect(plan.every((o) => !o.at.isBefore(now)), isTrue);
    // Maarrat Misrin's owner-verified Fajr on 2026-12-18 is 6:06.
    final fajr = plan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    expect(fajr.at.hour, 6);
    expect(fajr.at.minute, 6);
  });

  test('silent mode and a switched-off bell schedule nothing', () {
    final silent = PrayerSettings(
      notifyModes: {
        for (final p in obligatoryPrayers) p: PrayerNotifyMode.silent,
      },
    );
    expect(planAdhanNotifications(silent, now), isEmpty);
    final noBells = PrayerSettings(
      bellEnabled: {for (final p in Prayer.values) p: false},
    );
    expect(planAdhanNotifications(noBells, now), isEmpty);
  });

  test('pre-adhan, iqama, Friday and the special Fajr alarm are planned', () {
    final settings = PrayerSettings(
      preAdhanReminderMinutes: 15,
      iqamaReminderMinutes: 10,
      fridayReminder: true,
      fajrSpecialAlarm: true,
    );
    final plan = planAdhanNotifications(settings, now, days: 10);
    expect(plan.where((o) => o.kind == AdhanEventKind.preReminder), isNotEmpty);
    expect(plan.where((o) => o.kind == AdhanEventKind.iqama), isNotEmpty);
    expect(plan.where((o) => o.kind == AdhanEventKind.friday), isNotEmpty);
    final fajr = plan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    expect(fajr.fullScreen, isTrue);
  });

  test('ids are stable and distinct per kind, prayer and day', () {
    final a = adhanNotificationId(
      AdhanEventKind.adhan,
      Prayer.fajr,
      '2026-12-18',
    );
    final b = adhanNotificationId(
      AdhanEventKind.adhan,
      Prayer.fajr,
      '2026-12-18',
    );
    final c = adhanNotificationId(
      AdhanEventKind.iqama,
      Prayer.fajr,
      '2026-12-18',
    );
    final d = adhanNotificationId(
      AdhanEventKind.adhan,
      Prayer.fajr,
      '2026-12-19',
    );
    expect(a, b);
    expect(a, isNot(c));
    expect(a, isNot(d));
    expect(a, greaterThanOrEqualTo(0));
  });

  test('the managed id window covers yesterday through the plan end', () {
    final ids = allManagedAdhanIds(now);
    expect(
      ids,
      contains(
        adhanNotificationId(
          AdhanEventKind.adhan,
          Prayer.isha,
          adhanDayKey(DateTime(2026, 12, 17)),
        ),
      ),
    );
    expect(
      ids,
      contains(
        adhanNotificationId(
          AdhanEventKind.adhan,
          Prayer.fajr,
          adhanDayKey(DateTime(2026, 12, 28)),
        ),
      ),
    );
  });
}
