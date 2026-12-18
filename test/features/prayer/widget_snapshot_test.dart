import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  test('widget snapshot uses the app engine, offsets and per-prayer iqama', () {
    final settings = PrayerSettings(
      city: popularCities.first,
      iqamaMinutes: const {Prayer.fajr: 20, Prayer.maghrib: 5},
    );
    final now = DateTime(2026, 12, 18, 4, 30);
    final snapshot = PrayerWidgetService.buildSnapshot(
      settings: settings,
      now: now,
      dark: true,
      config: const PrayerWidgetConfig(
        family: PrayerWidgetFamily.gridImage,
        size: PrayerWidgetSize.large,
        ringColor: 0xFF0E5A4F,
        backgroundColor: 0xFF142520,
        opacity: 0.8,
      ),
    );
    expect(snapshot['dark'], isTrue);
    expect(snapshot['location'], settings.locationLabel);
    final days = snapshot['days']! as List<Object?>;
    expect(days.length, 32);
    final first = days.first! as Map<String, Object?>;
    final times = first['times']! as Map<String, Object?>;
    final fajr = times['fajr']! as Map<String, Object?>;
    final expectedWall = calculatePrayerTimes(
      date: DateTime(2026, 12, 18),
      latitude: settings.latitude,
      longitude: settings.longitude,
      utcOffsetHours: utcOffsetHoursForSettings(
        settings,
        DateTime(2026, 12, 18),
      ),
      method: settings.method,
      madhab: settings.madhab,
      adjustments: settings.adjustments,
      highLatitudeRule: settings.highLatitudeRule,
      isRamadan: isRamadanDate(DateTime(2026, 12, 18)),
    )[Prayer.fajr];
    final expectedMs =
        DateTime.utc(
              expectedWall.year,
              expectedWall.month,
              expectedWall.day,
              expectedWall.hour,
              expectedWall.minute,
              expectedWall.second,
            )
            .subtract(
              Duration(
                minutes:
                    (utcOffsetHoursForSettings(
                              settings,
                              DateTime(2026, 12, 18),
                            ) *
                            60)
                        .round(),
              ),
            )
            .millisecondsSinceEpoch;
    expect(fajr['ms'], expectedMs);
    expect(fajr['iqamaMinutes'], 20);
    expect((times['maghrib']! as Map<String, Object?>)['iqamaMinutes'], 5);
    expect((times['dhuhr']! as Map<String, Object?>)['iqamaMinutes'], 0);
    final config = snapshot['config']! as Map<String, Object?>;
    expect(config['family'], 'gridImage');
    expect(config['opacity'], 0.8);
  });

  test('no configured iqama stays zero in the snapshot', () {
    final snapshot = PrayerWidgetService.buildSnapshot(
      settings: PrayerSettings(),
      now: DateTime(2026, 12, 18, 12),
      dark: false,
      config: const PrayerWidgetConfig(),
    );
    final days = snapshot['days']! as List<Object?>;
    final times =
        (days.first! as Map<String, Object?>)['times']! as Map<String, Object?>;
    for (final key in ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha']) {
      expect((times[key]! as Map<String, Object?>)['iqamaMinutes'], 0);
    }
  });
}
