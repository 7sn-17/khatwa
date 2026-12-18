import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/prayer_store.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('settings round-trip through the store', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = RepoPrayerStore(prefs);
    final saved = PrayerSettings(
      city: cityByKey('لندن', 'GB'),
      useGps: true,
      gpsLatitude: 51.5,
      gpsLongitude: -0.12,
      gpsLabel: 'لندن، بريطانيا',
      method: Methods.isna,
      methodOverridden: true,
      madhab: AsrMadhab.hanafi,
      adjustments: const {Prayer.fajr: -2, Prayer.isha: 3},
      adjustmentsCustomised: true,
      highLatitudeRule: HighLatitudeRule.oneSeventh,
      notifyModes: {
        for (final p in obligatoryPrayers) p: PrayerNotifyMode.adhan,
        Prayer.asr: PrayerNotifyMode.silent,
      },
      bellEnabled: {
        for (final p in Prayer.values) p: p != Prayer.sunrise,
        Prayer.fajr: false,
      },
      adhanVoiceId: 'klcc',
      fajrVoiceId: 'fajr',
      adhanVolume: 0.45,
      preAdhanReminderMinutes: 15,
      iqamaReminderMinutes: 10,
      fajrSpecialAlarm: false,
      fridayReminder: false,
      vibration: false,
      fullScreenAdhan: false,
      silentDuringPrayer: true,
      silentDurationMinutes: 20,
      travelAutoUpdate: true,
      customFajrAngle: 19,
      customIshaAngle: 16,
    );
    await store.saveSettings(saved);
    final back = await store.loadSettings();
    expect(back, isNotNull);
    expect(back!.city.nameAr, 'لندن');
    expect(back.city.countryIso, 'GB');
    expect(back.useGps, isTrue);
    expect(back.gpsLatitude, closeTo(51.5, 0.0001));
    expect(back.gpsLabel, 'لندن، بريطانيا');
    expect(back.method.id, Methods.isna.id);
    expect(back.madhab, AsrMadhab.hanafi);
    expect(back.adjustments[Prayer.fajr], -2);
    expect(back.adjustmentsCustomised, isTrue);
    expect(back.highLatitudeRule, HighLatitudeRule.oneSeventh);
    expect(back.notifyModes[Prayer.asr], PrayerNotifyMode.silent);
    expect(back.bellEnabled[Prayer.fajr], isFalse);
    expect(back.adhanVoiceId, 'klcc');
    expect(back.adhanVolume, closeTo(0.45, 0.0001));
    expect(back.preAdhanReminderMinutes, 15);
    expect(back.fridayReminder, isFalse);
    expect(back.silentDuringPrayer, isTrue);
    expect(back.silentDurationMinutes, 20);
    expect(back.travelAutoUpdate, isTrue);
  });

  test('tracking round-trips and is bounded to the last 400 days', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = RepoPrayerStore(prefs);
    final start = DateTime(2025, 1, 1);
    final tracking = <String, Map<Prayer, DateTime>>{
      for (var i = 0; i < 410; i++)
        RepoPrayerStore.trackingKeyFor(start.add(Duration(days: i))): {
          Prayer.fajr: start.add(Duration(days: i, hours: 6)),
          Prayer.isha: start.add(Duration(days: i, hours: 20)),
        },
    };
    await store.saveTracking(tracking);
    final back = await store.loadTracking();
    expect(back.length, RepoPrayerStore.maxTrackingDays);
    expect(back.containsKey('2025-01-01'), isFalse);
    expect(back.containsKey('2026-02-14'), isTrue);
    expect(back.values.first[Prayer.fajr], isNotNull);
  });

  test('the GPS prompt flag is remembered', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = RepoPrayerStore(prefs);
    expect(await store.loadGpsPromptSeen(), isFalse);
    await store.saveGpsPromptSeen();
    expect(await store.loadGpsPromptSeen(), isTrue);
  });

  test('a corrupt settings blob falls back instead of throwing', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      RepoPrayerStore.settingsKey: '{not json',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = RepoPrayerStore(prefs);
    expect(await store.loadSettings(), isNull);
  });
}
