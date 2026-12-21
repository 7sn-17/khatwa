import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';

void main() {
  final now = DateTime(2026, 12, 18, 4);

  test('plans at least seven days ahead and never in the past', () {
    final plan = planAdhanNotifications(PrayerSettings(), now);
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
      fridayReminder: false,
      notifyModes: {
        for (final p in obligatoryPrayers) p: PrayerNotifyMode.silent,
      },
    );
    expect(planAdhanNotifications(silent, now), isEmpty);
    final noBells = PrayerSettings(
      fridayReminder: false,
      bellEnabled: {for (final p in Prayer.values) p: false},
    );
    expect(planAdhanNotifications(noBells, now), isEmpty);
  });

  test('pre-prayer, iqama and Friday notifications are planned', () {
    final settings = PrayerSettings(preAdhanReminderMinutes: 15);
    final plan = planAdhanNotifications(settings, now);
    expect(plan.where((o) => o.kind == AdhanEventKind.preReminder), isNotEmpty);
    expect(plan.where((o) => o.kind == AdhanEventKind.iqama), isNotEmpty);
    expect(plan.where((o) => o.kind == AdhanEventKind.friday), isNotEmpty);
    final fajr = plan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    expect(fajr.mode, PrayerNotifyMode.notification);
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

  test('iqama alerts can be disabled without affecting other alerts', () {
    final settings = PrayerSettings(
      iqamaAlertsEnabled: false,
      preAdhanReminderMinutes: 15,
    );
    final plan = planAdhanNotifications(settings, now);
    expect(plan.where((o) => o.kind == AdhanEventKind.iqama), isEmpty);
    expect(
      plan.where((o) => o.kind == AdhanEventKind.adhan).map((o) => o.prayer),
      containsAll(obligatoryPrayers),
    );
    expect(plan.where((o) => o.kind == AdhanEventKind.preReminder), isNotEmpty);
    expect(plan.where((o) => o.kind == AdhanEventKind.friday), isNotEmpty);
    // Existing scheduled iqama notifications are in the stale set so the
    // scheduler cancels them on the next reschedule.
    final stale = staleAdhanIds(plan, now);
    expect(
      stale,
      contains(
        adhanNotificationId(
          AdhanEventKind.iqama,
          Prayer.fajr,
          adhanDayKey(DateTime(2026, 12, 18)),
        ),
      ),
    );
  });

  test('iqama fires at the app-fixed offset for every obligatory prayer', () {
    final plan = planAdhanNotifications(PrayerSettings(), now);
    const expected = {
      Prayer.fajr: 20,
      Prayer.dhuhr: 15,
      Prayer.asr: 15,
      Prayer.maghrib: 10,
      Prayer.isha: 15,
    };
    for (final entry in expected.entries) {
      final adhan = plan.firstWhere(
        (o) => o.kind == AdhanEventKind.adhan && o.prayer == entry.key,
      );
      final iqama = plan.firstWhere(
        (o) => o.kind == AdhanEventKind.iqama && o.prayer == entry.key,
      );
      expect(iqama.at.difference(adhan.at), Duration(minutes: entry.value));
      expect(iqama.adhanAt, adhan.at);
      expect(iqama.iqamaAt, iqama.at);
    }
    expect(plan.where((o) => o.prayer == Prayer.sunrise), isEmpty);
  });

  test('legacy stored iqama values never change the fixed offsets', () {
    final settings = PrayerSettings(
      iqamaReminderMinutes: 45,
      iqamaMinutes: const {Prayer.fajr: 5, Prayer.maghrib: 60},
    );
    expect(settings.iqamaMinutesFor(Prayer.fajr), 20);
    expect(settings.iqamaMinutesFor(Prayer.dhuhr), 15);
    expect(settings.iqamaMinutesFor(Prayer.asr), 15);
    expect(settings.iqamaMinutesFor(Prayer.maghrib), 10);
    expect(settings.iqamaMinutesFor(Prayer.isha), 15);
    expect(settings.iqamaMinutesFor(Prayer.sunrise), 0);
  });

  group('notification copy', () {
    AdhanOccurrence occurrence(AdhanEventKind kind, DateTime at) =>
        AdhanOccurrence(
          id: 1,
          kind: kind,
          prayer: Prayer.asr,
          at: at,
          adhanAt: DateTime(2026, 12, 19, 15, 4),
          iqamaAt: DateTime(2026, 12, 19, 15, 19),
          mode: PrayerNotifyMode.notification,
        );

    test('pre-reminder names the wait, body gives both times', () {
      final copy = adhanNotificationCopy(
        occurrence(AdhanEventKind.preReminder, DateTime(2026, 12, 19, 14, 54)),
      );
      expect(copy.title, 'العصر بعد 10 دقائق');
      expect(copy.body, 'الأذان 3:04 م · الإقامة 3:19 م');
    });

    test('adhan title is the event, body adds time and iqama wait', () {
      final copy = adhanNotificationCopy(
        occurrence(AdhanEventKind.adhan, DateTime(2026, 12, 19, 15, 4)),
      );
      expect(copy.title, 'حان وقت صلاة العصر');
      expect(copy.body, '3:04 م · الإقامة بعد 15 دقيقة — حيّ على الصلاة');
    });

    test('iqama title is the event, body adds the time', () {
      final copy = adhanNotificationCopy(
        occurrence(AdhanEventKind.iqama, DateTime(2026, 12, 19, 15, 19)),
      );
      expect(copy.title, 'إقامة صلاة العصر الآن');
      expect(copy.body, '3:19 م · تقبّل الله صلاتك');
    });

    test('Friday copy does not duplicate itself', () {
      final copy = adhanNotificationCopy(
        AdhanOccurrence(
          id: 2,
          kind: AdhanEventKind.friday,
          prayer: Prayer.dhuhr,
          at: DateTime(2026, 12, 18, 12, 15),
          adhanAt: DateTime(2026, 12, 18, 12, 15),
          iqamaAt: DateTime(2026, 12, 18, 12, 30),
          mode: PrayerNotifyMode.notification,
        ),
      );
      expect(copy.title, 'حان وقت صلاة الجمعة');
      expect(copy.body, '12:15 م · الإقامة 12:30 م — حيّ على الصلاة');
    });
  });
}
