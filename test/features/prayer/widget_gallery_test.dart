import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('live preview applies per-element colours and saves per widget', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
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
                'config': jsonEncode(<String, Object?>{
                  'family': 'minimal',
                  'size': 'medium',
                  'ringColor': 0xFFFFFFFF,
                  'nameColor': 0xFFFFFFFF,
                }),
              },
            ];
          }
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    final c = PrayerController();
    await c.init();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) =>
            Directionality(textDirection: TextDirection.rtl, child: child!),
        home: PrayerTheme(child: PrayerWidgetGalleryScreen(controller: c)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PrayerWidgetPreview), findsOneWidget);
    var preview = tester.widget<PrayerWidgetPreview>(
      find.byType(PrayerWidgetPreview),
    );
    expect(preview.config.family, PrayerWidgetFamily.minimal);
    expect(preview.config.nameColor, 0xFFFFFFFF);

    // Index 1 in the curated palette is plain black. The ListView builds
    // lazily, so scroll down until the name-colour row exists.
    final blackDot = find.byKey(const ValueKey('name_color_1'));
    for (var i = 0; i < 10 && blackDot.evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
    }
    expect(blackDot, findsOneWidget);
    await tester.ensureVisible(blackDot);
    await tester.tap(blackDot);
    await tester.pumpAndSettle();
    // Scroll back to the live preview to inspect the applied colour.
    for (
      var i = 0;
      i < 10 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    preview = tester.widget<PrayerWidgetPreview>(
      find.byType(PrayerWidgetPreview),
    );
    expect(preview.config.nameColor, 0xFF000000);
    // The colour stays on the ring and time; it is not forced everywhere.
    expect(preview.config.ringColor, 0xFFFFFFFF);
    expect(preview.config.timeColor, 0xFFFFFFFF);
    expect(
      calls.any(
        (call) =>
            call.method == 'setWidgetConfig' &&
            (call.arguments as Map)['widgetId'] == 42,
      ),
      isTrue,
    );

    // Choosing another family starts a new pin and updates the live preview.
    final gridChip = find.byKey(const ValueKey('widget_family_grid'));
    await tester.ensureVisible(gridChip);
    await tester.tap(gridChip);
    await tester.pumpAndSettle();
    for (
      var i = 0;
      i < 10 && find.byType(PrayerWidgetPreview).evaluate().isEmpty;
      i++
    ) {
      await tester.drag(find.byType(ListView), const Offset(0, 350));
      await tester.pumpAndSettle();
    }
    preview = tester.widget<PrayerWidgetPreview>(
      find.byType(PrayerWidgetPreview),
    );
    expect(preview.config.family, PrayerWidgetFamily.grid);
    c.dispose();
  });
}
