import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the next-prayer family is selectable and serialises its config', () {
    const config = PrayerWidgetConfig(
      family: PrayerWidgetFamily.minimal,
      size: PrayerWidgetSize.medium,
      ringColor: 0xFFC08A2E,
      backgroundColor: 0xFF142520,
      opacity: 0.7,
    );
    final round = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(config.toJson()),
    );
    expect(round.family, PrayerWidgetFamily.minimal);
    expect(round.size, PrayerWidgetSize.medium);
    expect(round.ringColor, 0xFFC08A2E);
    expect(PrayerWidgetFamily.minimal.arabic, 'الصلاة القادمة');
  });

  test(
    'per-widget config and pin config travel over the device channel',
    () async {
      const channel = MethodChannel('khatwa/prayer_device');
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            calls.add(call);
            if (call.method == 'widgetInstances') {
              return <Object?>[
                <String, Object?>{
                  'id': 42,
                  'family': 'minimal',
                  'size': 'medium',
                  'config': '{"ringColor":123}',
                },
                <String, Object?>{
                  'id': 77,
                  'family': 'circular',
                  'size': 'small',
                  'config': '',
                },
              ];
            }
            return true;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      final instances = await PrayerDevice.widgetInstances();
      expect(instances.map((e) => e['id']), <int>[42, 77]);
      expect(instances.first['family'], 'minimal');

      final json = '{"family":"circular","size":"small","ringColor":99}';
      expect(await PrayerDevice.setWidgetConfig(42, json), isTrue);
      expect(
        calls.any(
          (c) =>
              c.method == 'setWidgetConfig' &&
              (c.arguments as Map)['widgetId'] == 42 &&
              (c.arguments as Map)['config'] == json,
        ),
        isTrue,
      );

      expect(
        await PrayerDevice.requestPinWidget(
          'minimal',
          'large',
          configJson: json,
        ),
        isTrue,
      );
      expect(
        calls.any(
          (c) =>
              c.method == 'requestPinWidget' &&
              (c.arguments as Map)['family'] == 'minimal' &&
              (c.arguments as Map)['size'] == 'large' &&
              (c.arguments as Map)['config'] == json,
        ),
        isTrue,
      );
    },
  );

  test('widget snapshot uses the app engine, offsets and per-prayer iqama', () {
    final settings = PrayerSettings(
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
