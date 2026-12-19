import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

Widget _host(Widget child, {bool dark = false}) => MaterialApp(
  theme: AppTheme.light,
  darkTheme: AppTheme.dark,
  themeMode: dark ? ThemeMode.dark : ThemeMode.light,
  builder: (context, child) =>
      Directionality(textDirection: TextDirection.rtl, child: child!),
  home: Scaffold(body: Center(child: child)),
);

void main() {
  testWidgets('every widget family and size renders without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final c = PrayerController();
    await c.init();
    for (final family in PrayerWidgetFamily.values) {
      for (final size in PrayerWidgetSize.values) {
        final config = PrayerWidgetConfig(family: family, size: size);
        await tester.pumpWidget(
          _host(PrayerWidgetPreview(controller: c, config: config)),
        );
        await tester.pump();
        expect(
          tester.takeException(),
          isNull,
          reason: '${family.key}/${size.key} overflowed',
        );
      }
    }
    c.dispose();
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
      family: PrayerWidgetFamily.circular,
      size: PrayerWidgetSize.medium,
      ringColor: 0xFFFFFFFF,
      countdownColor: 0xFFFFFFFF,
      nameColor: 0xFF000000,
      timeColor: 0xFFC9A227,
    );
    await tester.pumpWidget(
      _host(PrayerWidgetPreview(controller: c, config: config)),
    );
    await tester.pump();
    final texts = tester
        .widgetList<Text>(find.byType(Text))
        .toList(growable: false);
    expect(texts.any((t) => t.style?.color == const Color(0xFF000000)), isTrue);
    expect(texts.any((t) => t.style?.color == const Color(0xFFC9A227)), isTrue);
    expect(texts.any((t) => t.style?.color == const Color(0xFFFFFFFF)), isTrue);
    c.dispose();
  });
}
