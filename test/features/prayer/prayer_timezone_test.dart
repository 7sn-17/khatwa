import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/travel_service.dart';

class _RecordingScheduler implements AdhanScheduler {
  int reschedules = 0;
  PrayerSettings? last;

  @override
  Future<void> init() async {}

  @override
  Future<void> reschedule(PrayerSettings settings) async {
    reschedules++;
    last = settings;
  }

  @override
  Future<void> cancelAll() async {}

  @override
  Future<void> snooze(
    Prayer prayer, {
    int minutes = 5,
    PrayerSettings? settings,
  }) async {}

  @override
  Future<bool> exactAlarmPermitted() async => true;

  @override
  Future<void> requestExactAlarmPermission() async {}

  @override
  Future<bool> notificationsPermitted() async => true;

  @override
  Future<void> requestNotificationPermission() async {}

  @override
  Future<bool> batteryExemptionGranted() async => true;

  @override
  Future<void> requestBatteryExemption() async {}

  @override
  Future<bool> fullScreenIntentPermitted() async => true;

  @override
  Future<void> requestFullScreenIntentPermission() async {}
}

void main() {
  const london = City(
    'لندن',
    'المملكة المتحدة',
    'GB',
    51.507,
    -0.128,
    'Europe/London',
    0,
  );
  const makkah = City(
    'مكة المكرمة',
    'السعودية',
    'SA',
    21.4225,
    39.8262,
    'Asia/Riyadh',
    3,
  );

  test(
    'the background timezone refresh reschedules the stored settings',
    () async {
      final store = InMemoryPrayerStore();
      final settings = PrayerSettings(city: london);
      await store.saveSettings(settings);
      final scheduler = _RecordingScheduler();

      expect(
        await runPrayerTimezoneRefresh(store: store, scheduler: scheduler),
        isTrue,
      );
      expect(scheduler.reschedules, 1);
      expect(scheduler.last!.city.timeZone, 'Europe/London');

      // Nothing saved means nothing armed: never create alarms for a member who
      // never opened the section.
      final empty = _RecordingScheduler();
      expect(
        await runPrayerTimezoneRefresh(
          store: InMemoryPrayerStore(),
          scheduler: empty,
        ),
        isTrue,
      );
      expect(empty.reschedules, 0);
    },
  );

  test('the in-app timezone event reschedules immediately', () async {
    final stream = StreamController<void>();
    final scheduler = _RecordingScheduler();
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
      compass: InMemoryCompassService(),
      player: InMemoryAdhanPlayer(),
      timeZoneChanges: stream.stream,
    );
    await controller.init();
    await controller.activate();
    final before = scheduler.reschedules;
    stream.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(scheduler.reschedules, before + 1);
    controller.dispose();
    await stream.close();
  });

  test('a timezone change re-posts the same stable ids, never duplicates', () {
    final now = DateTime(2026, 12, 18, 4);
    final londonPlan = planAdhanNotifications(
      PrayerSettings(city: london),
      now,
    );
    final makkahPlan = planAdhanNotifications(
      PrayerSettings(city: makkah),
      now,
    );
    // Same day/kind/prayer ids in both zones: rescheduling replaces in place.
    expect(
      londonPlan.map((o) => o.id).toSet(),
      makkahPlan.map((o) => o.id).toSet(),
    );
    expect(
      londonPlan.map((o) => o.id).toSet().length,
      londonPlan.length,
      reason: 'no duplicate id inside one plan',
    );
    final londonIds = londonPlan.map((o) => o.id).toSet();
    final makkahIds = makkahPlan.map((o) => o.id).toSet();
    expect(staleAdhanIds(londonPlan, now).intersection(londonIds), isEmpty);
    expect(staleAdhanIds(makkahPlan, now).intersection(makkahIds), isEmpty);

    // The times themselves really differ between the two zones.
    final londonFajr = londonPlan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    final makkahFajr = makkahPlan.firstWhere(
      (o) => o.kind == AdhanEventKind.adhan && o.prayer == Prayer.fajr,
    );
    expect(londonFajr.at, isNot(makkahFajr.at));

    // Rolling to the next day cancels yesterday's ids and posts today's.
    final tomorrow = DateTime(2026, 12, 19, 4);
    final nextPlan = planAdhanNotifications(
      PrayerSettings(city: london),
      tomorrow,
    );
    final stale = staleAdhanIds(nextPlan, tomorrow);
    expect(
      stale,
      contains(
        adhanNotificationId(
          AdhanEventKind.adhan,
          Prayer.fajr,
          adhanDayKey(DateTime(2026, 12, 18)),
        ),
      ),
    );
    expect(nextPlan.map((o) => o.id).toSet().intersection(stale), isEmpty);
  });
}
