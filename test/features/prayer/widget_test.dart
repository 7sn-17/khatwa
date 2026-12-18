import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(PrayerController c, {bool dark = false, double textScale = 1}) {
  return MaterialApp(
    theme: prayerLightTheme(),
    darkTheme: prayerDarkTheme(),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
    ),
    home: PrayerScreen(controller: c),
  );
}

void main() {
  testWidgets('main screen: tabs, prayers, no method text', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(wrap(c));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('مواقيت الصلاة'), findsOneWidget);
    expect(find.text('المواقيت'), findsOneWidget);
    expect(find.text('صلاتي'), findsOneWidget);
    expect(find.text('تدبّر'), findsOneWidget);
    expect(find.text('الفجر'), findsWidgets);
    // Method/madhab must never appear on the main screen.
    expect(find.textContaining('رابطة العالم'), findsNothing);
    expect(find.textContaining('الجمهور'), findsNothing);

    await tester.tap(find.text('صلاتي'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.textContaining('من 5'), findsOneWidget);
    // Correct Arabic weekday names present.
    expect(find.text('السبت'), findsOneWidget);
    expect(find.text('الجمعة'), findsOneWidget);

    await tester.tap(find.text('تدبّر'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('آية أخرى'), findsOneWidget);
    c.dispose();
  });

  testWidgets('dark mode + 1.3x font renders without overflow', (tester) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(wrap(c, dark: true, textScale: 1.3));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    c.dispose();
  });

  testWidgets('settings: madhab inline toggle, no sub-screen', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(
      MaterialApp(
        theme: prayerLightTheme(),
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: PrayerSettingsScreen(controller: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('مذهب العصر'), findsOneWidget);
    expect(find.text('الجمهور'), findsOneWidget);
    expect(find.text('الحنفي'), findsOneWidget);
    await tester.tap(find.text('الحنفي'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.settings.madhab, AsrMadhab.hanafi);
    c.dispose();
  });
}
