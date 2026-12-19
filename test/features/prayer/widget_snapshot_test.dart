import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'every element colour round-trips and the palette offers white/black',
    () {
      const config = PrayerWidgetConfig(
        family: PrayerWidgetFamily.minimal,
        size: PrayerWidgetSize.large,
        ringColor: 0xFFC08A2E,
        nameColor: 0xFF000000,
        timeColor: 0xFF2B7A78,
        titleColor: 0xFFD8C3A5,
        backgroundColor: 0xFF142520,
        opacity: 0.7,
      );
      final round = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(config.toJson()),
      );
      expect(round.family, PrayerWidgetFamily.minimal);
      expect(round.size, PrayerWidgetSize.large);
      expect(round.ringColor, 0xFFC08A2E);
      expect(round.countdownColor, 0xFFFFFFFF);
      expect(round.nameColor, 0xFF000000);
      expect(round.timeColor, 0xFF2B7A78);
      expect(round.titleColor, 0xFFD8C3A5);
      expect(round.backgroundColor, 0xFF142520);
      expect(round.opacity, 0.7);
      expect(PrayerWidgetFamily.minimal.arabic, 'المصغّر الشفاف');
      expect(kPrayerWidgetPalette.first.argb, 0xFFFFFFFF);
      expect(kPrayerWidgetPalette[1].argb, 0xFF000000);
      expect(kPrayerWidgetPalette.length, greaterThanOrEqualTo(12));
      expect(prayerWidgetSwatchName(0xFFFFFFFF), 'أبيض');
      expect(prayerWidgetSwatchName(0xFF000000), 'أسود');
    },
  );

  test(
    'legacy config falls back to the ring colour and white/black defaults',
    () {
      final legacy = PrayerWidgetConfig.fromJson(<String, dynamic>{
        'family': 'circular',
        'size': 'small',
        'ringColor': 0xFF2F6B5E,
        'backgroundColor': 0xFFFFFFFF,
        'opacity': 1.0,
      });
      expect(legacy.ringColor, 0xFF2F6B5E);
      expect(legacy.nameColor, 0xFF2F6B5E);
      expect(legacy.timeColor, 0xFF2F6B5E);
      expect(legacy.countdownColor, 0xFF2F6B5E);
      expect(legacy.opacity, 1.0);
      final fresh = PrayerWidgetConfig.fromJson(const <String, dynamic>{});
      expect(fresh.family, PrayerWidgetFamily.circular);
      expect(fresh.ringColor, 0xFFFFFFFF);
      expect(fresh.nameColor, 0xFFFFFFFF);
      expect(fresh.timeColor, 0xFFFFFFFF);
      expect(fresh.countdownColor, 0xFFFFFFFF);
    },
  );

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

      const json = '{"family":"circular","size":"small","ringColor":99}';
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
    // Iqama is app-determined per prayer, not a per-widget/user choice.
    expect(fajr['iqamaMinutes'], settings.iqamaMinutesFor(Prayer.fajr));
    expect(fajr['timeShort'], '06:06');
    expect(fajr['time'], contains('6:06'));
    expect(snapshot['previousIshaMs'], isA<int>());
    expect(
      (times['maghrib']! as Map<String, Object?>)['iqamaMinutes'],
      settings.iqamaMinutesFor(Prayer.maghrib),
    );
    expect(
      (times['dhuhr']! as Map<String, Object?>)['iqamaMinutes'],
      settings.iqamaMinutesFor(Prayer.dhuhr),
    );
    final config = snapshot['config']! as Map<String, Object?>;
    expect(config['family'], 'gridImage');
    expect(config['opacity'], 0.8);
  });

  test('snapshot carries the app-determined iqama for every prayer', () {
    final settings = PrayerSettings();
    final snapshot = PrayerWidgetService.buildSnapshot(
      settings: settings,
      now: DateTime(2026, 12, 18, 12),
      dark: false,
      config: const PrayerWidgetConfig(),
    );
    final days = snapshot['days']! as List<Object?>;
    final times =
        (days.first! as Map<String, Object?>)['times']! as Map<String, Object?>;
    for (final prayer in obligatoryPrayers) {
      expect(
        (times[prayer.name]! as Map<String, Object?>)['iqamaMinutes'],
        settings.iqamaMinutesFor(prayer),
      );
      expect(settings.iqamaMinutesFor(prayer), greaterThan(0));
    }
  });

  test('the eight designs carry the simulation names, keys and defaults', () {
    expect(PrayerWidgetFamily.values.length, 8);
    const expected = <PrayerWidgetFamily, (String, String)>{
      PrayerWidgetFamily.circular: ('circular', 'الدائرة الشفافة'),
      PrayerWidgetFamily.glassBar: ('glassBar', 'الشريط الزجاجي'),
      PrayerWidgetFamily.gridImage: ('gridImage', 'بطاقة الصورة'),
      PrayerWidgetFamily.grid: ('grid', 'شبكة اليوم'),
      PrayerWidgetFamily.arc: ('arc', 'قوس النهار'),
      PrayerWidgetFamily.list: ('list', 'قائمة اليوم'),
      PrayerWidgetFamily.minimal: ('minimal', 'المصغّر الشفاف'),
      PrayerWidgetFamily.date: ('date', 'التاريخ بخط عربي'),
    };
    for (final entry in expected.entries) {
      expect(entry.key.key, entry.value.$1);
      expect(entry.key.arabic, entry.value.$2);
      final fresh = PrayerWidgetConfig.defaultsFor(entry.key);
      expect(fresh.family, entry.key);
      expect(
        fresh.elementColors.every((c) => c == 0xFFFFFFFF),
        isTrue,
        reason: '${entry.key.key} must default to white elements',
      );
      expect(fresh.showIqama, isTrue);
      expect(entry.key.supportedSizes, contains(fresh.size));
    }
    expect(
      PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.circular)
          .effectiveBackgroundMode,
      PrayerWidgetBackgroundMode.transparent,
    );
    expect(
      PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.minimal)
          .effectiveBackgroundMode,
      PrayerWidgetBackgroundMode.transparent,
    );
    expect(
      PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.glassBar)
          .effectiveBackgroundMode,
      PrayerWidgetBackgroundMode.glass,
    );
    for (final family in [
      PrayerWidgetFamily.gridImage,
      PrayerWidgetFamily.grid,
      PrayerWidgetFamily.arc,
      PrayerWidgetFamily.list,
      PrayerWidgetFamily.date,
    ]) {
      expect(
        PrayerWidgetConfig.defaultsFor(family).effectiveBackgroundMode,
        PrayerWidgetBackgroundMode.dark,
        reason: family.key,
      );
    }
  });

  test('background mode and showIqama round-trip; legacy JSON defaults', () {
    const config = PrayerWidgetConfig(
      family: PrayerWidgetFamily.arc,
      backgroundMode: PrayerWidgetBackgroundMode.light,
      showIqama: false,
    );
    final json = config.toJson();
    expect(json['backgroundMode'], 'light');
    expect(json['showIqama'], isFalse);
    final round = PrayerWidgetConfig.fromJson(Map<String, dynamic>.from(json));
    expect(round.effectiveBackgroundMode, PrayerWidgetBackgroundMode.light);
    expect(round.showIqama, isFalse);

    // A config saved before these fields existed: family default background,
    // iqama shown.
    final legacy = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'glassBar',
      'ringColor': 0xFFFFFFFF,
    });
    expect(legacy.family, PrayerWidgetFamily.glassBar);
    expect(legacy.effectiveBackgroundMode, PrayerWidgetBackgroundMode.glass);
    expect(legacy.showIqama, isTrue);
    final bogus = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'date',
      'backgroundMode': 'sparkly',
      'showIqama': 'yes',
    });
    expect(bogus.effectiveBackgroundMode, PrayerWidgetBackgroundMode.dark);
  });

  test('light background flips white elements to black and back', () {
    final fresh = PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid);
    final light = fresh.applyingBackgroundMode(
      PrayerWidgetBackgroundMode.light,
    );
    expect(light.elementColors.every((c) => c == 0xFF000000), isTrue);
    final back = light.applyingBackgroundMode(PrayerWidgetBackgroundMode.dark);
    expect(back.elementColors.every((c) => c == 0xFFFFFFFF), isTrue);

    // A deliberately chosen colour is never flipped.
    final gold = fresh
        .copyWith(nameColor: 0xFFC08A2E)
        .applyingBackgroundMode(PrayerWidgetBackgroundMode.light);
    expect(gold.nameColor, 0xFFC08A2E);
    expect(gold.timeColor, 0xFF000000);

    final base = fresh.withBaseColor(0xFF0E5A4F);
    expect(base.elementColors.every((c) => c == 0xFF0E5A4F), isTrue);
  });
}
