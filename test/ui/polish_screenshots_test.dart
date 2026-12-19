import 'dart:io' show Platform;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_tab_screen.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const Key _shotKey = ValueKey<String>('polish_shot');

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

  // Package icon fonts are optional in the visual harness; try the shipped
  // asset names and keep going if a package layout differs.
  Future<void> attempt(String family, List<String> files) async {
    try {
      final loader = FontLoader(family);
      var added = false;
      for (final file in files) {
        try {
          loader.addFont(rootBundle.load(file));
          added = true;
        } on Object {
          // Try the next candidate path.
        }
      }
      if (added) await loader.load();
    } on Object {
      // Icons fall back to their test glyph; layout still renders.
    }
  }

  await attempt('LucideIcons', const <String>[
    'packages/lucide_icons_flutter/assets/fonts/lucide.ttf',
    'packages/lucide_icons_flutter/fonts/lucide.ttf',
  ]);
  await attempt('IconMonks', const <String>[
    'packages/icon_monks/assets/fonts/IconMonks.ttf',
    'packages/icon_monks/fonts/IconMonks.ttf',
    'packages/icon_monks/assets/fonts/icon_monks.ttf',
  ]);
}

Widget _app(Widget home, {bool dark = false}) {
  return MaterialApp(
    key: UniqueKey(),
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    locale: const Locale('ar'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: ScreenUtilInit(
      designSize: const Size(392.73, 800.73),
      builder: (_, _) => home,
    ),
  );
}

Future<void> _capture(WidgetTester tester, String name) async {
  await expectLater(
    find.byKey(_shotKey),
    matchesGoldenFile('screenshots/$name.png'),
  );
}

Future<void> _pumpShot(
  WidgetTester tester,
  Widget home, {
  required bool dark,
  Duration settle = const Duration(milliseconds: 250),
}) async {
  await tester.pumpWidget(
    RepaintBoundary(
      key: _shotKey,
      child: _app(home, dark: dark),
    ),
  );
  await tester.pump();
  await tester.pump(settle);
}

/// A plain home-screen-like backdrop used only by the visual harness. It is
/// not a launcher capture; the real placed-widget check is done on device.
class _PreviewHome extends StatelessWidget {
  const _PreviewHome({
    required this.config,
    required this.dark,
    required this.controller,
  });
  final PrayerWidgetConfig config;
  final bool dark;
  final PrayerController controller;

  @override
  Widget build(BuildContext context) {
    final colors = dark
        ? const [Color(0xFF102127), Color(0xFF294946), Color(0xFF0C1A17)]
        : const [Color(0xFFF4EFE5), Color(0xFFD9E8EC), Color(0xFFEADFD1)];
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: colors,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Positioned(
            left: -70,
            top: -55,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark ? const Color(0x22FFFFFF) : const Color(0x33FFFFFF),
              ),
            ),
          ),
          Positioned(
            right: -50,
            bottom: -80,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: dark ? const Color(0x1A9CC8C0) : const Color(0x22C7A56B),
              ),
            ),
          ),
          Center(
            child: PrayerWidgetPreview(controller: controller, config: config),
          ),
        ],
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await _loadFonts();
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });
  testWidgets('polish screenshots (light + dark)', (tester) async {
    // Capture only on the dedicated CI step with --update-goldens; the normal
    // test run skips this visual harness.
    if (Platform.environment['KHATWA_SHOTS'] != '1') return;
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final content = (await tester.runAsync(AdhkarContent.load))!;
    final items = content.forCategory(AdhkarCategoryId.morning);

    for (final dark in <bool>[false, true]) {
      final suffix = dark ? 'dark' : 'light';

      // Prayer times
      final c = PrayerController(timeZoneChanges: const Stream<void>.empty());
      await c.init();
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'prayer_times_$suffix');

      // صلاتي tracking (light + dark, shows the new wording)
      await tester.tap(find.text('صلاتي'));
      await tester.pump(const Duration(milliseconds: 550));
      await _capture(tester, 'prayer_tracking_$suffix');

      // Prayer settings
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerSettingsScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'prayer_settings_$suffix');

      // Prayer widgets gallery (circular + next-prayer family). Reset the
      // saved gallery default so both theme captures start from circular.
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerWidgetGalleryScreen(controller: c)),
        dark: dark,
        settle: const Duration(milliseconds: 500),
      );
      await _capture(tester, 'widgets_gallery_$suffix');
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('widget_family_minimal')),
        220,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('widget_family_minimal')));
      await tester.pump(const Duration(milliseconds: 300));
      await _capture(tester, 'widgets_gallery_minimal_$suffix');

      // Home-screen-like previews of every family, with white/black applied
      // and a mixed per-element colour example. Still a Flutter harness; the
      // real launcher check is on Hassan's device.
      final darkWall = dark;
      final circularBase = darkWall
          ? const PrayerWidgetConfig()
          : const PrayerWidgetConfig(
              ringColor: 0xFF000000,
              countdownColor: 0xFF000000,
              nameColor: 0xFF000000,
              timeColor: 0xFF000000,
            );
      final circularCustom = darkWall
          ? const PrayerWidgetConfig(
              countdownColor: 0xFFC9A227,
              timeColor: 0xFFD8C3A5,
            )
          : const PrayerWidgetConfig(
              ringColor: 0xFFC9A227,
              countdownColor: 0xFF000000,
              nameColor: 0xFF2F6B5E,
              timeColor: 0xFF000000,
            );
      final previewConfigs = <String, PrayerWidgetConfig>{
        'circular_${darkWall ? 'white' : 'black'}': circularBase,
        'circular_custom': circularCustom,
        'minimal': const PrayerWidgetConfig(family: PrayerWidgetFamily.minimal),
        'grid_image': const PrayerWidgetConfig(
          family: PrayerWidgetFamily.gridImage,
          opacity: 0.55,
        ),
        'grid': const PrayerWidgetConfig(family: PrayerWidgetFamily.grid),
        'list': const PrayerWidgetConfig(family: PrayerWidgetFamily.list),
      };
      for (final entry in previewConfigs.entries) {
        await _pumpShot(
          tester,
          _PreviewHome(controller: c, config: entry.value, dark: darkWall),
          dark: dark,
          settle: const Duration(milliseconds: 220),
        );
        await _capture(tester, 'widget_preview_${entry.key}_$suffix');
      }

      // Back to settings for the adhan accordion capture.
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerSettingsScreen(controller: c)),
        dark: dark,
      );

      // Adhan settings, with the inline permissions accordion open.
      await tester.tap(find.text('تنبيهات الصلاة'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.ensureVisible(
        find.byKey(const ValueKey('permissions_toggle')),
      );
      await tester.tap(find.byKey(const ValueKey('permissions_toggle')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await _capture(tester, 'notifications_settings_$suffix');

      // Location with the full grouped city list.
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerLocationScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'location_$suffix');

      c.dispose();

      // Adhkar landing
      await _pumpShot(
        tester,
        AdhkarLandingScreen(content: content),
        dark: dark,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await _capture(tester, 'adhkar_landing_$suffix');

      // Adhkar reading
      await _pumpShot(
        tester,
        AdhkarReadingScreen(
          title: 'أذكار الصباح',
          subtitle: 'حصن المسلم',
          items: items.take(2).toList(),
          variant: dark ? AdhkarVariant.night : AdhkarVariant.day,
        ),
        dark: dark,
      );
      await _capture(tester, 'adhkar_reading_$suffix');

      // Mushaf tab — isolated from auth and the QCF warm-up.
      final container = ProviderContainer(
        overrides: [
          currentUserProvider.overrideWith((ref) => null),
          qcfSearchWarmupProvider.overrideWith((ref) async {}),
        ],
      );
      addTearDown(container.dispose);
      await tester.pumpWidget(
        RepaintBoundary(
          key: _shotKey,
          child: UncontrolledProviderScope(
            container: container,
            child: _app(
              MushafScreen(scrollController: ScrollController()),
              dark: dark,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await _capture(tester, 'mushaf_$suffix');
    }
  });
}
