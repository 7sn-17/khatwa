/// The reading screen's type roles.
///
/// The dhikr itself is the only text whose size the member changes: every other
/// role is fixed. The fallback families are deliberately listed after the app's
/// own bundled face, so a device with a naskh font gets the familiar shape and
/// one without it still renders.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The reading screen's text styles, by role.
abstract final class AdhkarStyles {
  const AdhkarStyles._();

  /// The families tried after the app's own bundled face.
  static const List<String> fontFallback = <String>[
    'Noto Naskh Arabic',
    'Droid Arabic Naskh',
    'Roboto',
  ];

  /// The remembrance text, at the member's chosen [size].
  static TextStyle dhikr(double size, Color color) => TextStyle(
    fontSize: size,
    height: 1.95,
    fontWeight: FontWeight.w500,
    color: color,
    fontFamilyFallback: fontFallback,
  );

  /// The reading screen's own title, under the header artwork.
  static TextStyle headerTitle(Color color) => TextStyle(
    fontSize: 22,
    height: 1.2,
    fontWeight: FontWeight.w800,
    color: color,
    fontFamilyFallback: fontFallback,
  );

  /// The header's supporting line.
  static TextStyle headerSubtitle(Color color) => TextStyle(
    fontSize: 13,
    height: 1.4,
    fontWeight: FontWeight.w500,
    color: color,
    fontFamilyFallback: fontFallback,
  );

  /// A card footer half's label.
  static TextStyle footerLabel(Color color, {required bool enabled}) =>
      TextStyle(
        fontSize: 12.5,
        height: 1.2,
        fontWeight: FontWeight.w700,
        color: enabled ? color : color.withValues(alpha: 0.45),
        fontFamilyFallback: fontFallback,
      );

  /// The progress line's «تم إنجاز X من Y».
  static TextStyle progressCount(Color color) => TextStyle(
    fontSize: 12.5,
    height: 1.2,
    fontWeight: FontWeight.w700,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    fontFamilyFallback: fontFallback,
  );

  /// The progress line's percentage.
  static TextStyle progressPercent(Color color) => TextStyle(
    fontSize: 12.5,
    height: 1.2,
    fontWeight: FontWeight.w800,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
    fontFamilyFallback: fontFallback,
  );

  /// The «Aa» glyph in the font-size control.
  static TextStyle fontGlyph(Color color) => TextStyle(
    fontSize: 15,
    height: 1.1,
    fontWeight: FontWeight.w800,
    color: color,
    fontFamilyFallback: fontFallback,
  );
}
