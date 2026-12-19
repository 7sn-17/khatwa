import 'dart:io' show Platform;

import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

/// Visual verification of the eight widget designs against the approved
/// simulation: dark wallpaper, light wallpaper (black elements) and the
/// iqama state. Gated like the polish screenshots — captures only on the
/// dedicated step:
///   KHATWA_SHOTS=1 flutter test --update-goldens \
///     test/ui/widget_verification_test.dart
const Key _shotKey = ValueKey<String>('widget_verification_shot');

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
    // Umm al-Qura for 2026-12-19, as the native calendar supplies it.
    hijriOverride: '10 رجب 1448 هـ',
  );
}

Future<void> _loadFonts() async {
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final file in files) {
      loader.addFont(rootBundle.load(file));
    }
    await loader.load();
  }

  await load('IBM Plex Sans Arabic', const <String>[
    'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf',
    'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Medium.ttf',
    'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-SemiBold.ttf',
    'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Bold.ttf',
  ]);
  await load('Amiri', const <String>[
    'assets/fonts/amiri/Amiri-Regular.ttf',
    'assets/fonts/amiri/Amiri-Bold.ttf',
  ]);
  await load('Lucide', const <String>['assets/fonts/lucide/lucide.ttf']);
}

Widget _board({
  required Color wallpaper,
  required bool black,
  required bool iqama,
}) {
  return MaterialApp(
    theme: AppTheme.light,
    home: Scaffold(
      backgroundColor: wallpaper,
      body: RepaintBoundary(
        key: _shotKey,
        child: Container(
          color: wallpaper,
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final family in PrayerWidgetFamily.values) ...[
                PrayerWidgetPreview(
                  config: black
                      ? PrayerWidgetConfig.defaultsFor(family)
                            .applyingBackgroundMode(
                              PrayerWidgetBackgroundMode.light,
                            )
                      : PrayerWidgetConfig.defaultsFor(family),
                  data: _data(iqama: iqama),
                ),
                const SizedBox(height: 18),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('widget designs verification boards', (tester) async {
    if (Platform.environment['KHATWA_SHOTS'] != '1') return;
    await _loadFonts();
    tester.view.physicalSize = const Size(460, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> capture(String name, Widget board) async {
      await tester.pumpWidget(board);
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pump();
      await expectLater(
        find.byKey(_shotKey),
        matchesGoldenFile('screenshots/$name.png'),
      );
    }

    await capture(
      'widget_designs_dark',
      _board(wallpaper: const Color(0xFF101613), black: false, iqama: false),
    );
    await capture(
      'widget_designs_light',
      _board(wallpaper: const Color(0xFFE9EDEA), black: true, iqama: false),
    );
    await capture(
      'widget_designs_iqama',
      _board(wallpaper: const Color(0xFF101613), black: false, iqama: true),
    );
  });
}
