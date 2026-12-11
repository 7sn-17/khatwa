import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';

void main() {
  // The native launch frame is a flat colour the system paints *before* any
  // Dart runs, so it can only be kept in step with the Flutter splash by hand:
  // `tool/generate_brand_assets.mjs` hardcodes the brand emerald, while
  // `LaunchScreen` paints `KhatwaColors.hero`. If the two drift, the handoff
  // reads as two screens — a visible flash, which is exactly what the splash
  // work removed. This reads the generator's own constant so an edit to either
  // side fails here instead of on a device.
  test('the native launch ground matches the splash hero colour', () {
    final hero = KhatwaColors.hero.toARGB32() & 0xFFFFFF;
    final hex = '#${hero.toRadixString(16).padLeft(6, '0').toUpperCase()}';

    final source = File('tool/generate_brand_assets.mjs').readAsStringSync();
    final match = RegExp(r"const HERO = '(#[0-9A-Fa-f]{6})';")
        .firstMatch(source);

    expect(
      match,
      isNotNull,
      reason: 'const HERO was not found in tool/generate_brand_assets.mjs',
    );
    expect(
      match!.group(1)!.toUpperCase(),
      hex,
      reason:
          'the native launch ground (tool/generate_brand_assets.mjs → HERO, '
          'painted as splash_background by LaunchTheme) must equal the '
          'Flutter splash ground (KhatwaColors.hero = $hex)',
    );
  });
}
