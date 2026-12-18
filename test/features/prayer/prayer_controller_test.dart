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

class _FakeCompass implements CompassService {
  @override
  Stream<double?> get headingDegrees => const Stream<double?>.empty();

  @override
  Stream<double> get accuracyDegrees => const Stream<double>.empty();

  @override
  Future<void> setLocation(double latitude, double longitude) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test('a denied permission leaves the city and schedules nothing', () async {
    final scheduler = _RecordingScheduler();
    final location = _FakeLocation();
    final controller = PrayerController(
      store: InMemoryPrayerStore(),
      scheduler: scheduler,
      location: location,
      compass: _FakeCompass(),
      player: InMemoryAdhanPlayer(),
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
      compass: _FakeCompass(),
      player: InMemoryAdhanPlayer(),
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
      compass: _FakeCompass(),
      player: InMemoryAdhanPlayer(),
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
      compass: _FakeCompass(),
      player: InMemoryAdhanPlayer(),
    );
    await controller.init();
    await controller.activate();
    final before = scheduler.reschedules;
    await controller.setMadhab(AsrMadhab.hanafi);
    await controller.setAdjustment(Prayer.asr, 4);
    await controller.update((s) => s.iqamaReminderMinutes = 10);
    expect(scheduler.reschedules, before + 3);
    controller.dispose();
  });
}
