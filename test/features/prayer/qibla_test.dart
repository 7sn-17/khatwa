import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/presentation/prayer_entry_theme.dart';
import 'package:khatwa/features/prayer/presentation/qibla_screen.dart';
import 'package:khatwa/features/prayer/prayer.dart';
import 'package:material_ui/material_ui.dart';

class _FakeCompass implements CompassService {
  final heading = StreamController<double?>.broadcast();
  final accuracy = StreamController<double>.broadcast();

  @override
  Stream<double?> get headingDegrees => heading.stream;
  @override
  Stream<double> get accuracyDegrees => accuracy.stream;
  @override
  Future<void> setLocation(double latitude, double longitude) async {}
  @override
  Future<void> dispose() async {
    await heading.close();
    await accuracy.close();
  }
}

void main() {
  testWidgets('the qibla reaches an aligned state and hides a low-accuracy '
      'hint until the sensor is actually low', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final compass = _FakeCompass();
    final c = PrayerController(compass: compass);
    await c.init();
    final bearing = qiblaFrom(
      c.settings.latitude,
      c.settings.longitude,
    ).bearingDegrees;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: PrayerTheme(child: QiblaScreen(controller: c)),
      ),
    );
    await tester.pump();
    compass.accuracy.add(5);
    compass.heading.add(bearing);
    await tester.pump(const Duration(milliseconds: 900));
    expect(find.text('أنت باتجاه القبلة'), findsOneWidget);
    expect(find.textContaining('معايرة'), findsNothing);

    compass.accuracy.add(25);
    await tester.pump();
    expect(find.textContaining('معايرة'), findsOneWidget);
    c.dispose();
  });
}
