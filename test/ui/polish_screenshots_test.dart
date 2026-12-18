import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_reading_screen.dart';
import 'package:khatwa/features/mushaf/application/qcf_providers.dart';
import 'package:khatwa/features/mushaf/presentation/mushaf_tab_screen.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/prayer_screen.dart';
import 'package:khatwa/features/prayer/presentation/qibla_screen.dart';
import 'package:khatwa/features/prayer/presentation/settings_screens.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_screen.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:material_ui/material_ui.dart';

const Key _shotKey = ValueKey<String>('polish_shot');
final Directory _out = Directory('build/screenshots');

Widget _app(Widget home, {bool dark = false}) {
  return MaterialApp(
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
  _out.createSync(recursive: true);
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_shotKey),
  );
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 2));
  if (image == null) throw StateError('no image for $name');
  final data = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  image.dispose();
  if (data == null) throw StateError('no png for $name');
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  File('${_out.path}/$name.png').writeAsBytesSync(bytes);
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

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
  });

  testWidgets('polish screenshots (light + dark)', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    final content = await AdhkarContent.load();
    final items = content.forCategory(AdhkarCategoryId.morning);

    for (final dark in <bool>[false, true]) {
      final suffix = dark ? 'dark' : 'light';

      // Prayer times
      final c = PrayerController();
      await c.init();
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'prayer_times_$suffix');

      // Prayer settings
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerSettingsScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'prayer_settings_$suffix');

      // Adhan settings, with the inline permissions accordion open.
      await tester.tap(find.text('الأذان والتنبيهات'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byKey(const ValueKey('permissions_toggle')));
      await tester.pump(const Duration(milliseconds: 350));
      await _capture(tester, 'adhan_settings_$suffix');

      // Location with the full grouped city list.
      await _pumpShot(
        tester,
        PrayerTheme(child: PrayerLocationScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'location_$suffix');

      // Qibla
      await _pumpShot(
        tester,
        PrayerTheme(child: QiblaScreen(controller: c)),
        dark: dark,
      );
      await _capture(tester, 'qibla_$suffix');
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

      // Mushaf tab
      await tester.pumpWidget(
        RepaintBoundary(
          key: _shotKey,
          child: ProviderScope(
            overrides: [
              currentUserProvider.overrideWith((ref) => null),
              qcfSearchWarmupProvider.overrideWith((ref) async {}),
            ],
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
