import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';

class _RecordingScheduler implements AdhanScheduler {
  int reschedules = 0;
  int cancels = 0;
  PrayerSettings? last;

  @override
  Future<void> init() async {}

  @override
  Future<void> reschedule(PrayerSettings settings) async {
    reschedules++;
    last = settings;
  }

  @override
  Future<void> cancelAll() async => cancels++;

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
}

class _FakeLocation implements LocationService {
  _FakeLocation({this.permitted = false, this.position});

  bool permitted;
  ({double latitude, double longitude, String? label})? position;

  @override
  Future<bool> hasPermission() async => permitted;

  @override
  Future<bool> requestPermission() async => permitted;

  @override
  Future<bool> hasBackgroundPermission() async => false;

  @override
  Future<void> openAppSettings() async {}

  @override
  Future<({double latitude, double longitude, String? label})?>
  currentPosition() async => position;
}

void main() {
  test('a denied permission leaves the city and schedules nothing', () async {
    final scheduler = _RecordingScheduler();
    final location = _FakeLocation();
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
      location: location,
    );
    await controller.init();
    final ok = await controller.useGps();
    expect(ok, isFalse);
    expect(controller.settings.useGps, isFalse);
    expect(scheduler.reschedules, 0);
    controller.dispose();
  });

  test('a granted permission stores the fix and reschedules', () async {
    final scheduler = _RecordingScheduler();
    final location = _FakeLocation(
      permitted: true,
      position: (latitude: 51.507, longitude: -0.128, label: 'لندن، بريطانيا'),
    );
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
      location: location,
    );
    await controller.init();
    final ok = await controller.useGps();
    expect(ok, isTrue);
    expect(controller.settings.useGps, isTrue);
    expect(controller.settings.gpsLabel, 'لندن، بريطانيا');
    expect(controller.settings.gpsLatitude, 51.507);
    expect(scheduler.reschedules, 1);
    controller.dispose();
  });

  test('activating saves the defaults and arms the scheduler once', () async {
    final scheduler = _RecordingScheduler();
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
    );
    await controller.init();
    expect(controller.hasSavedSettings, isFalse);
    await controller.onAppOpen();
    expect(scheduler.reschedules, 0);
    await controller.activate();
    expect(controller.hasSavedSettings, isTrue);
    expect(scheduler.reschedules, 1);
    await controller.setBell(Prayer.fajr, false);
    expect(scheduler.reschedules, 2);
    expect(scheduler.last!.bellEnabled[Prayer.fajr], isFalse);
    controller.dispose();
  });

  test('every settings change is rescheduled', () async {
    final scheduler = _RecordingScheduler();
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
    );
    await controller.init();
    await controller.activate();
    final before = scheduler.reschedules;
    await controller.setMadhab(AsrMadhab.hanafi);
    await controller.setAdjustment(Prayer.asr, 4);
    await controller.update((s) => s.iqamaReminderMinutes = 10);
    await controller.setIqamaAlertsEnabled(false);
    expect(scheduler.reschedules, before + 4);
    expect(scheduler.last!.iqamaAlertsEnabled, isFalse);
    controller.dispose();
  });

  test('iqama offsets are app-fixed and sunrise has none', () async {
    final store = InMemoryPrayerStore();
    await store.saveSettings(
      PrayerSettings(
        iqamaReminderMinutes: 45,
        iqamaMinutes: const {Prayer.fajr: 5},
      ),
    );
    final controller = PrayerController(
      store: store,
      scheduler: _RecordingScheduler(),
    );
    await controller.init();
    expect(controller.iqamaMinutesFor(Prayer.fajr), 20);
    expect(controller.iqamaMinutesFor(Prayer.dhuhr), 15);
    expect(controller.iqamaMinutesFor(Prayer.asr), 15);
    expect(controller.iqamaMinutesFor(Prayer.maghrib), 10);
    expect(controller.iqamaMinutesFor(Prayer.isha), 15);
    expect(controller.iqamaMinutesFor(Prayer.sunrise), 0);
    expect(
      controller.iqamaTimeFor(Prayer.fajr),
      controller.today[Prayer.fajr].add(const Duration(minutes: 20)),
    );
    expect(controller.iqamaTimeFor(Prayer.sunrise), isNull);
    controller.dispose();
  });
}
