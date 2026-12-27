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
        ringColor: 0xFFC08A2E,
        nameColor: 0xFF000000,
        timeColor: 0xFF2B7A78,
        titleColor: 0xFFD8C3A5,
        dateColor: 0xFFC08A2E,
        clockColor: 0xFF2B7A78,
        prayerLineColor: 0xFFD8C3A5,
        remainingColor: 0xFF000000,
      );
      final round = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(config.toJson()),
      );
      expect(round.family, PrayerWidgetFamily.minimal);
      expect(round.background, PrayerWidgetBackground.transparent);
      expect(round.ringColor, 0xFFC08A2E);
      expect(round.countdownColor, 0xFFFFFFFF);
      expect(round.nameColor, 0xFF000000);
      expect(round.timeColor, 0xFF2B7A78);
      expect(round.titleColor, 0xFFD8C3A5);
      expect(round.dateColor, 0xFFC08A2E);
      expect(round.clockColor, 0xFF2B7A78);
      expect(round.prayerLineColor, 0xFFD8C3A5);
      expect(round.remainingColor, 0xFF000000);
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
        'ringColor': 0xFF2F6B5E,
        // Removed background/size fields in older configs are ignored.
        'backgroundMode': 'light',
        'backgroundColor': 0xFFFFFFFF,
        'opacity': 1.0,
        'size': 'small',
      });
      expect(legacy.ringColor, 0xFF2F6B5E);
      expect(legacy.nameColor, 0xFF2F6B5E);
      expect(legacy.timeColor, 0xFF2F6B5E);
      expect(legacy.countdownColor, 0xFF2F6B5E);
      expect(legacy.dateColor, 0xFF2F6B5E);
      expect(legacy.clockColor, 0xFF2F6B5E);
      expect(legacy.prayerLineColor, 0xFF2F6B5E);
      expect(legacy.remainingColor, 0xFF2F6B5E);
      final fresh = PrayerWidgetConfig.fromJson(const <String, dynamic>{});
      expect(fresh.family, PrayerWidgetFamily.circular);
      expect(fresh.ringColor, 0xFFFFFFFF);
      expect(fresh.nameColor, 0xFFFFFFFF);
      expect(fresh.timeColor, 0xFFFFFFFF);
      expect(fresh.countdownColor, 0xFFFFFFFF);
    },
  );

  test('content scale defaults to 100%, round-trips and clamps to 70–160%', () {
    final fresh = PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.circular);
    expect(fresh.contentScale, 1.0);
    expect(fresh.contentScalePercent, 100);
    expect(fresh.toJson()['contentScale'], 1.0);
    expect(fresh.toJson().containsKey('contentScale'), isTrue);

    // Existing configs written before the control carry no value and stay at
    // 100%, so placed widgets do not change look on upgrade.
    final legacy = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'minimal',
      'ringColor': 0xFFFFFFFF,
    });
    expect(legacy.contentScale, 1.0);
    expect(legacy.contentScalePercent, 100);

    for (final percent in <int>[70, 85, 100, 125, 160]) {
      final custom = fresh.copyWith(contentScale: percent / 100);
      final round = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(custom.toJson()),
      );
      expect(round.contentScale, percent / 100);
      expect(round.contentScalePercent, percent);
      expect(round.toJson()['contentScale'], percent / 100);
    }

    expect(
      PrayerWidgetConfig.fromJson(<String, dynamic>{'contentScale': 0.1})
          .contentScale,
      0.7,
    );
    expect(
      PrayerWidgetConfig.fromJson(<String, dynamic>{'contentScale': 9.0})
          .contentScale,
      1.6,
    );
    expect(
      PrayerWidgetConfig.fromJson(<String, dynamic>{'contentScale': 'huge'})
          .contentScale,
      1.0,
    );
    expect(
      PrayerWidgetConfig.fromJson(<String, dynamic>{'contentScale': double.nan})
          .contentScale,
      1.0,
    );
    expect(fresh.copyWith(contentScale: 2.5).contentScale, 1.6);
    expect(fresh.copyWith(contentScale: 0.2).contentScale, 0.7);
    expect(
      normalizePrayerWidgetContentScale(kPrayerWidgetContentScaleMin),
      0.7,
    );
    expect(
      normalizePrayerWidgetContentScale(kPrayerWidgetContentScaleMax),
      1.6,
    );
    expect(
      normalizePrayerWidgetContentScale(kPrayerWidgetContentScaleDefault),
      1.0,
    );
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
                  'config': '{"ringColor":123}',
                },
                <String, Object?>{'id': 77, 'family': 'circular', 'config': ''},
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

      const json = '{"family":"circular","ringColor":99}';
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
        await PrayerDevice.requestPinWidget('minimal', configJson: json),
        isTrue,
      );
      expect(
        calls.any(
          (c) =>
              c.method == 'requestPinWidget' &&
              (c.arguments as Map)['family'] == 'minimal' &&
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
        ringColor: 0xFF142520,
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
    expect(config.containsKey('opacity'), isFalse);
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

  test('the eight designs carry names, keys, defaults and backgrounds', () {
    expect(PrayerWidgetFamily.values.length, 8);
    const expected = <PrayerWidgetFamily, (String, String)>{
      PrayerWidgetFamily.circular: ('circular', 'الدائرة الشفافة'),
      PrayerWidgetFamily.glassBar: ('glassBar', 'الشريط الزجاجي'),
      PrayerWidgetFamily.gridImage: ('gridImage', 'بطاقة الصورة'),
      PrayerWidgetFamily.grid: ('grid', 'شبكة اليوم'),
      PrayerWidgetFamily.arc: ('arc', 'قوس النهار'),
      PrayerWidgetFamily.list: ('list', 'قائمة اليوم'),
      PrayerWidgetFamily.minimal: ('minimal', 'المصغّر الشفاف'),
      PrayerWidgetFamily.timeDate: ('timeDate', 'الوقت والتاريخ'),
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
      expect(
        fresh.background,
        PrayerWidgetConfig.defaultBackgroundFor(entry.key),
      );
      final json = fresh.toJson();
      expect(json['background'], fresh.background.key);
      expect(json.containsKey('backgroundMode'), isFalse);
      expect(json.containsKey('backgroundColor'), isFalse);
      expect(json.containsKey('opacity'), isFalse);
      expect(json.containsKey('size'), isFalse);
      expect(json['contentScale'], 1.0);
    }
    expect(
      PrayerWidgetConfig.defaultBackgroundFor(PrayerWidgetFamily.grid),
      PrayerWidgetBackground.dark,
    );
    expect(
      PrayerWidgetConfig.defaultBackgroundFor(PrayerWidgetFamily.glassBar),
      PrayerWidgetBackground.glass,
    );
  });

  test('showIqama round-trips; legacy background/size JSON is ignored', () {
    const config = PrayerWidgetConfig(
      family: PrayerWidgetFamily.arc,
      showIqama: false,
    );
    final json = config.toJson();
    expect(json['showIqama'], isFalse);
    expect(json.containsKey('backgroundMode'), isFalse);
    final round = PrayerWidgetConfig.fromJson(Map<String, dynamic>.from(json));
    expect(round.showIqama, isFalse);

    final legacy = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'glassBar',
      'ringColor': 0xFFFFFFFF,
      'backgroundMode': 'light',
      'size': 'large',
    });
    expect(legacy.family, PrayerWidgetFamily.glassBar);
    expect(legacy.showIqama, isTrue);
    final bogus = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'timeDate',
      'showIqama': 'yes',
    });
    expect(bogus.family, PrayerWidgetFamily.timeDate);
    expect(bogus.showIqama, isTrue);
  });

  test('base colour sets every element; per-element copyWith works', () {
    final fresh = PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid);
    final base = fresh.withBaseColor(0xFF0E5A4F);
    expect(base.elementColors.every((c) => c == 0xFF0E5A4F), isTrue);
    final gold = fresh.copyWith(nameColor: 0xFFC08A2E);
    expect(gold.nameColor, 0xFFC08A2E);
    expect(gold.timeColor, 0xFFFFFFFF);
  });

  test('background persists per instance and chooses harmonious defaults', () {
    const custom = PrayerWidgetConfig(
      family: PrayerWidgetFamily.timeDate,
      ringColor: 0xFF123456,
      nameColor: 0xFF123456,
    );
    final round = PrayerWidgetConfig.fromJson(
      Map<String, dynamic>.from(
        custom.withBackground(PrayerWidgetBackground.liquid).toJson(),
      ),
    );
    expect(round.background, PrayerWidgetBackground.liquid);
    // A custom palette is never silently overwritten by a background change.
    expect(round.ringColor, 0xFF123456);
    expect(round.nameColor, 0xFF123456);
    // A still-default palette follows the background: black on solid light.
    final fresh = PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.circular)
        .withBackground(PrayerWidgetBackground.light);
    expect(fresh.background, PrayerWidgetBackground.light);
    expect(fresh.elementColors.every((c) => c == 0xFF000000), isTrue);
    final back = fresh.withBackground(PrayerWidgetBackground.liquid);
    expect(back.elementColors.every((c) => c == 0xFFFFFFFF), isTrue);
    // Legacy JSON without a background keeps each family's existing look.
    final legacy = PrayerWidgetConfig.fromJson(<String, dynamic>{
      'family': 'grid',
      'ringColor': 0xFFFFFFFF,
    });
    expect(legacy.background, PrayerWidgetBackground.dark);
  });

  test('every material background persists and keeps harmonious defaults', () {
    expect(
      PrayerWidgetBackground.values.map((b) => b.key),
      containsAll(<String>[
        'transparent',
        'glass',
        'dark',
        'light',
        'liquid',
        'night',
        'golden',
        'mist',
        'waves',
      ]),
    );
    for (final background in PrayerWidgetBackground.values) {
      final fresh = PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid)
          .withBackground(background);
      expect(fresh.background, background);
      final expectedInk =
          background == PrayerWidgetBackground.light ||
              background == PrayerWidgetBackground.mist ||
              background == PrayerWidgetBackground.golden
          ? 0xFF000000
          : 0xFFFFFFFF;
      expect(
        fresh.elementColors.every((c) => c == expectedInk),
        isTrue,
        reason: '${background.key} defaults to its harmonious ink',
      );
      final round = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(fresh.toJson()),
      );
      expect(round.background, background);
      expect(round.toJson()['background'], background.key);
      // Custom colours survive every later background switch and round-trip.
      final custom = fresh.copyWith(
        ringColor: 0xFF123456,
        dateColor: 0xFF654321,
        remainingColor: 0xFFABCDEF,
      );
      final next = background == PrayerWidgetBackground.golden
          ? PrayerWidgetBackground.waves
          : PrayerWidgetBackground.golden;
      final moved = PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(custom.withBackground(next).toJson()),
      );
      expect(moved.background, next);
      expect(moved.ringColor, 0xFF123456);
      expect(moved.dateColor, 0xFF654321);
      expect(moved.remainingColor, 0xFFABCDEF);
    }
  });

  test('circular countdown hides seconds at an hour and keeps them under', () {
    expect(
      formatCircleCountdown(const Duration(hours: 5, minutes: 29, seconds: 12)),
      '5:29',
    );
    expect(formatCircleCountdown(const Duration(hours: 2)), '2:00');
    expect(
      formatCircleCountdown(const Duration(minutes: 12, seconds: 34)),
      '12:34',
    );
    expect(formatCircleCountdown(Duration.zero), '00:00');
    expect(formatCircleCountdown(const Duration(seconds: -3)), '00:00');
  });

  test('time/date circle formatting: Hijri line, remaining, iqama clamp', () {
    expect(
      formatCompactRemaining(const Duration(hours: 5, minutes: 29)),
      '5س 29د',
    );
    expect(formatCompactRemaining(const Duration(hours: 2)), '2س');
    expect(formatCompactRemaining(const Duration(minutes: 45)), '45د');
    expect(formatCompactRemaining(Duration.zero), '0د');
    expect(formatCompactRemaining(const Duration(minutes: -5)), '0د');
    expect(
      formatWidgetRemaining(const Duration(minutes: 12), iqama: true),
      'الإقامة 12د',
    );
    expect(
      formatWidgetRemaining(const Duration(seconds: -30), iqama: true),
      'الإقامة 0د',
    );
    final hm = hijriDayMonth(
      DateTime(2026, 12, 19),
      ummAlQuraLabel: '10 رجب 1448 هـ',
    );
    expect(hm.day, '١٠');
    expect(hm.month, 'رجب');
    final fallback = hijriDayMonth(DateTime(2026, 12, 19));
    expect(fallback.day, isNot(isEmpty));
    expect(fallback.month, isNotEmpty);
    expect(arabicIndicNumber(11), '١١');
  });
}
