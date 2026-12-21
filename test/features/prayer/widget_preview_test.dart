import 'dart:io' show Platform;

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:khatwa/features/prayer/presentation/widget_surface.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {bool dark = false, double textScale = 1}) =>
    MaterialApp(
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
      ),
      home: Scaffold(body: Center(child: child)),
    );

/// Fixed live-ish data matching the approved simulation (Saturday, Asr next).
PrayerWidgetPreviewData _data({bool iqama = false}) {
  DateTime at(int h, int m) => DateTime(2026, 12, 19, h, m);
  return PrayerWidgetPreviewData(
    now: iqama ? at(15, 6) : at(12, 53),
    prayer: Prayer.asr,
    time: iqama ? at(15, 19) : at(15, 4),
    countdown: iqama
        ? const Duration(minutes: 12, seconds: 30)
        : const Duration(hours: 2, minutes: 11, seconds: 4),
    times: {
      Prayer.fajr: at(6, 7),
      Prayer.sunrise: at(7, 31),
      Prayer.dhuhr: at(12, 30),
      Prayer.asr: at(15, 4),
      Prayer.maghrib: at(17, 24),
      Prayer.isha: at(18, 49),
    },
    location: 'معرة مصرين، سوريا',
    heroAsset: 'assets/prayer/hero_sunset.jpg',
    iqamaPhase: iqama,
    iqamaTime: iqama ? at(15, 19) : null,
    progress: 0.42,
  );
}

void main() {
  testWidgets('every widget family renders without overflow', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    for (final family in PrayerWidgetFamily.values) {
      final config = PrayerWidgetConfig.defaultsFor(family);
      await tester.pumpWidget(
        _host(PrayerWidgetPreview(controller: c, config: config)),
      );
      await tester.pump();
      expect(
        tester.takeException(),
        isNull,
        reason: '${family.key} overflowed',
      );
    }
    c.dispose();
  });

  testWidgets('all eight designs render from fixed data, iqama included', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final iqama in [false, true]) {
      for (final family in PrayerWidgetFamily.values) {
        await tester.pumpWidget(
          _host(
            PrayerWidgetPreview(
              config: PrayerWidgetConfig.defaultsFor(family),
              data: _data(iqama: iqama),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${family.key} iqama=$iqama overflowed',
        );
      }
    }
  });

  testWidgets('designs show their simulation content', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> pump(PrayerWidgetFamily family, {bool iqama = false}) async {
      await tester.pumpWidget(
        _host(
          PrayerWidgetPreview(
            config: PrayerWidgetConfig.defaultsFor(family),
            data: _data(iqama: iqama),
          ),
        ),
      );
      await tester.pump();
    }

    await pump(PrayerWidgetFamily.circular);
    expect(find.text('متبقٍّ على الأذان'), findsOneWidget);
    expect(find.text('2:11:04'), findsOneWidget);
    expect(find.text('العصر'), findsOneWidget);

    await pump(PrayerWidgetFamily.circular, iqama: true);
    expect(find.text('متبقٍّ على الإقامة'), findsOneWidget);
    expect(find.text('12:30'), findsOneWidget);

    await pump(PrayerWidgetFamily.glassBar);
    expect(find.text('الصلاة القادمة'), findsOneWidget);
    expect(find.text('بعد'), findsOneWidget);

    await pump(PrayerWidgetFamily.grid);
    expect(find.text('مواقيت اليوم'), findsOneWidget);
    expect(find.text('الفجر'), findsOneWidget);
    expect(find.text('العشاء'), findsOneWidget);

    await pump(PrayerWidgetFamily.arc);
    expect(find.text('الفجر'), findsOneWidget);
    expect(find.text('العشاء'), findsOneWidget);
    expect(find.text('الصلاة القادمة'), findsOneWidget);

    await pump(PrayerWidgetFamily.list, iqama: true);
    expect(find.text('الإقامة'), findsOneWidget);
    // Clean rows: no status circles or check marks (owner, 2026-12-19).
    expect(find.byIcon(LucideIcons.check), findsNothing);
    expect(find.text('القادمة'), findsOneWidget);

    await pump(PrayerWidgetFamily.timeDate);
    final hm = hijriDayMonth(_data().now);
    expect(find.text(hm.day), findsOneWidget);
    expect(find.text(hm.month), findsOneWidget);
    expect(find.text('العصر 3:04'), findsOneWidget);
    expect(find.text('2س 11د'), findsOneWidget);

    await pump(PrayerWidgetFamily.timeDate, iqama: true);
    expect(find.text('الإقامة 12د'), findsOneWidget);
  });

  testWidgets('every design renders at small and large boxes', (tester) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final family in PrayerWidgetFamily.values) {
      for (final box in const [Size(150, 90), Size(420, 260)]) {
        await tester.pumpWidget(
          _host(
            SizedBox.fromSize(
              size: box,
              child: PrayerWidgetPreview(
                config: PrayerWidgetConfig.defaultsFor(family),
                data: _data(),
              ),
            ),
            textScale: 1.6,
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${family.key}/$box overflowed',
        );
      }
    }
  });

  testWidgets(
    'content scale extremes fit every family, especially circle and time-date',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final family in PrayerWidgetFamily.values) {
        final boxes =
            family == PrayerWidgetFamily.circular ||
                family == PrayerWidgetFamily.timeDate
            ? const [Size(90, 90), Size(320, 320)]
            : const [Size(150, 90), Size(420, 280)];
        for (final scale in const [0.7, 1.6]) {
          for (final box in boxes) {
            await tester.pumpWidget(
              _host(
                SizedBox.fromSize(
                  size: box,
                  child: PrayerWidgetPreview(
                    config: PrayerWidgetConfig.defaultsFor(family)
                        .copyWith(contentScale: scale),
                    data: _data(iqama: family == PrayerWidgetFamily.list),
                  ),
                ),
                textScale: 1.6,
              ),
            );
            await tester.pump();
            expect(
              tester.takeException(),
              isNull,
              reason: '${family.key} scale=$scale box=$box',
            );
          }
        }
      }
    },
  );

  testWidgets('content scale grows circle and time-date content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<double> sizeOf(
      PrayerWidgetFamily family,
      double scale,
      String label,
    ) async {
      await tester.pumpWidget(
        _host(
          SizedBox(
            width: 300,
            height: 300,
            child: PrayerWidgetPreview(
              config: PrayerWidgetConfig.defaultsFor(family)
                  .copyWith(contentScale: scale),
              data: _data(),
            ),
          ),
        ),
      );
      await tester.pump();
      final text = tester
          .widgetList<Text>(find.byType(Text))
          .firstWhere((t) => t.data == label);
      return text.style!.fontSize!;
    }

    final normalCircle = await sizeOf(
      PrayerWidgetFamily.circular,
      1.0,
      'العصر',
    );
    final bigCircle = await sizeOf(PrayerWidgetFamily.circular, 1.6, 'العصر');
    final smallCircle = await sizeOf(PrayerWidgetFamily.circular, 0.7, 'العصر');
    expect(bigCircle, greaterThan(normalCircle * 1.5));
    expect(smallCircle, lessThan(normalCircle * 0.8));

    final hm = hijriDayMonth(_data().now);
    final normalDate = await sizeOf(PrayerWidgetFamily.timeDate, 1.0, hm.day);
    final bigDate = await sizeOf(PrayerWidgetFamily.timeDate, 1.6, hm.day);
    final smallDate = await sizeOf(PrayerWidgetFamily.timeDate, 0.7, hm.day);
    expect(bigDate, greaterThan(normalDate * 1.5));
    expect(smallDate, lessThan(normalDate * 0.8));
  });

  testWidgets('preview shows white/black and per-element colours applied', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    const config = PrayerWidgetConfig(
      nameColor: 0xFF000000,
      timeColor: 0xFFC08A2E,
    );
    await tester.pumpWidget(
      _host(PrayerWidgetPreview(controller: c, config: config)),
    );
    await tester.pump();
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .toList(growable: false);
    expect(texts.any((t) => t.style?.color == const Color(0xFF000000)), isTrue);
    expect(texts.any((t) => t.style?.color == const Color(0xFFC08A2E)), isTrue);
    expect(texts.any((t) => t.style?.color == const Color(0xFFFFFFFF)), isTrue);
    c.dispose();
  });

  testWidgets('every background renders without overflow on two families', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final family in [
      PrayerWidgetFamily.circular,
      PrayerWidgetFamily.timeDate,
      PrayerWidgetFamily.grid,
      PrayerWidgetFamily.glassBar,
    ]) {
      for (final background in PrayerWidgetBackground.values) {
        await tester.pumpWidget(
          _host(
            PrayerWidgetPreview(
              config: PrayerWidgetConfig.defaultsFor(family)
                  .withBackground(background),
              data: _data(),
            ),
          ),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${family.key}/${background.key} overflowed',
        );
      }
    }
  });

  testWidgets('every non-transparent background paints the real surface', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final background in PrayerWidgetBackground.values) {
      await tester.pumpWidget(
        _host(
          PrayerWidgetPreview(
            config: PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily.grid)
                .withBackground(background),
            data: _data(),
          ),
        ),
      );
      await tester.pump();
      final surface = find.byWidgetPredicate(
        (w) =>
            w is CustomPaint &&
            w.painter is PrayerWidgetSurfacePainter &&
            (w.painter! as PrayerWidgetSurfacePainter).background == background,
      );
      if (background == PrayerWidgetBackground.transparent) {
        expect(surface, findsNothing);
      } else {
        expect(surface, findsOneWidget, reason: background.key);
      }
    }
  });

  // Golden capture follows test/ui/polish_screenshots_test.dart: only on the
  // dedicated step (KHATWA_SHOTS=1 flutter test --update-goldens), never in
  // the normal run.
  testWidgets('golden: the eight designs on a dark wallpaper', (tester) async {
    if (Platform.environment['KHATWA_SHOTS'] != '1') return;
    Future<void> load(String family, List<String> files) async {
      final loader = FontLoader(family);
      for (final file in files) {
        loader.addFont(rootBundle.load(file));
      }
      await loader.load();
    }

    await load('IBM Plex Sans Arabic', const [
      'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Bold.ttf',
    ]);
    await load('Amiri', const [
      'assets/fonts/amiri/Amiri-Regular.ttf',
      'assets/fonts/amiri/Amiri-Bold.ttf',
    ]);
    await load('packages/lucide_icons_flutter/Lucide', const [
      'assets/fonts/lucide/lucide.ttf',
    ]);
    tester.view.physicalSize = const Size(780, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    const shotKey = ValueKey<String>('widget_designs_shot');
    await tester.pumpWidget(
      _host(
        RepaintBoundary(
          key: shotKey,
          child: Container(
            color: const Color(0xFF141A17),
            padding: const EdgeInsets.all(16),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final family in PrayerWidgetFamily.values) ...[
                    PrayerWidgetPreview(
                      config: PrayerWidgetConfig.defaultsFor(family),
                      data: _data(),
                    ),
                    const SizedBox(height: 18),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    // Let the hero image decode before capturing.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 300)),
    );
    await tester.pump();
    await expectLater(
      find.byKey(shotKey),
      matchesGoldenFile('goldens/widget_designs.png'),
    );
  });
}
