import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

Widget wrap(PrayerController c, {bool dark = false, double textScale = 1}) {
  return MaterialApp(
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
    home: PrayerScreen(controller: c),
  );
}

void main() {
  testWidgets('main screen has only the two prayer tabs and no method text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(wrap(c));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('مواقيت الصلاة'), findsOneWidget);
    // Share today's times sits beside the existing widget and settings icons.
    expect(find.byKey(const ValueKey('prayer_share_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('prayer_widgets_button')), findsOneWidget);
    expect(find.text('المواقيت'), findsOneWidget);
    expect(find.text('صلاتي'), findsOneWidget);
    expect(find.text('تدبّر'), findsNothing);
    expect(find.text('الفجر'), findsWidgets);
    // Method/madhab and the iqama line must never appear on the main screen.
    expect(find.textContaining('رابطة العالم'), findsNothing);
    expect(find.textContaining('الجمهور'), findsNothing);
    expect(find.textContaining('الإقامة'), findsNothing);

    await tester.tap(find.text('صلاتي'));
    await tester.pump(const Duration(milliseconds: 450));
    expect(find.text('صليت في المسجد 0 من 5'), findsOneWidget);
    expect(find.text('السبت'), findsOneWidget);
    expect(find.text('الجمعة'), findsOneWidget);

    // Marking a prayer animates its check control and moves the ring/count.
    final check = find.byKey(const ValueKey('prayer_check_fajr'));
    await tester.tap(check);
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pumpAndSettle();
    expect(find.text('1/5'), findsOneWidget);
    c.dispose();
  });

  testWidgets('prayer row has one mode icon beside time and cycles on tap', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(wrap(c));
    await tester.pump(const Duration(milliseconds: 100));

    // No written pill under any prayer name.
    expect(find.text('أذان'), findsNothing);
    expect(find.text('تنبيه'), findsNothing);
    expect(find.text('بدون'), findsNothing);
    expect(find.byType(PopupMenuButton<PrayerNotifyMode>), findsNothing);

    final modeButton = find.byKey(const ValueKey('prayer_mode_fajr'));
    expect(modeButton, findsOneWidget);
    expect(
      find.descendant(of: modeButton, matching: find.byType(Text)),
      findsNothing,
    );
    expect(c.settings.notifyModes[Prayer.fajr], PrayerNotifyMode.notification);
    await tester.tap(modeButton);
    await tester.pump(const Duration(milliseconds: 60));
    expect(c.settings.notifyModes[Prayer.fajr], PrayerNotifyMode.silent);
    await tester.tap(modeButton);
    await tester.pump(const Duration(milliseconds: 60));
    expect(c.settings.notifyModes[Prayer.fajr], PrayerNotifyMode.notification);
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

  testWidgets('settings: madhab inline toggle, permissions expand inline', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: PrayerSettingsScreen(controller: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('مذهب العصر'), findsOneWidget);
    expect(find.text('القبلة'), findsNothing);
    expect(find.text('الجمهور'), findsOneWidget);
    expect(find.text('الحنفي'), findsOneWidget);
    await tester.tap(find.text('الحنفي'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(c.settings.madhab, AsrMadhab.hanafi);

    // Open adhan settings, then expand permissions in place.
    await tester.tap(find.text('تنبيهات الصلاة'));
    await tester.pumpAndSettle();
    expect(find.text('الأذونات'), findsOneWidget);
    expect(find.byKey(const ValueKey('permissions_content')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('permissions_toggle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('permissions_content')), findsOneWidget);
    expect(find.text('المنبه الدقيق'), findsOneWidget);
    expect(find.text('استثناء البطارية'), findsOneWidget);
    // Still on the same adhan settings route (no second screen pushed).
    expect(find.text('صوت الأذان'), findsNothing);
    c.dispose();
  });

  testWidgets('iqama settings can disable iqama alerts', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: PrayerSettingsScreen(controller: c),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('الإقامة'));
    await tester.pumpAndSettle();
    expect(find.text('تنبيهات الإقامة'), findsOneWidget);
    final toggle = find.byKey(const ValueKey('iqama_alerts_switch'));
    expect(toggle, findsOneWidget);
    expect(c.settings.iqamaAlertsEnabled, isTrue);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(c.settings.iqamaAlertsEnabled, isFalse);
    c.dispose();
  });

  testWidgets('the city list shows and scrolls all cities', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: PrayerLocationScreen(controller: c),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('استخدام موقعي الحالي'), findsOneWidget);
    expect(find.byKey(const ValueKey('city_list')), findsOneWidget);
    // A far-away city (beyond the old 12-city popular list) is reachable by
    // scrolling the full grouped list.
    final farCity = allCities[allCities.length - 1];
    final list = find.byKey(const ValueKey('city_list'));
    for (
      var i = 0;
      i < 80 && find.text(farCity.nameAr).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(list, const Offset(0, -700));
      await tester.pump();
    }
    expect(find.text(farCity.nameAr), findsOneWidget);
    c.dispose();
  });
}
