import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AdhkarStyles {
  const AdhkarStyles._();

  /// The default dhikr text and prefix face: Droid Naskh Shift Alt, bundled
  /// from the Android Open Source Project under Apache 2.0. The picker offers
  /// a curated set of additional free/open Arabic faces; the reference, note
  /// and counters always stay in the UI family below.
  static const String arabicFontFamily = 'DroidNaskhShiftAlt';

  /// The app's one UI family, used for the small reference/note lines.
  static const String uiFontFamily = 'IBM Plex Sans Arabic';

  static const List<String> arabicFallback = [
    'NotoNaskhArabic',
    'Amiri',
    'IBM Plex Sans Arabic',
    'Droid Arabic Naskh',
    'Roboto',
  ];

  static const double minFontSize = 20;
  static const double maxFontSize = 40;
  static const double defaultFontSize = minFontSize;
  static const double fontStep = 2;

  static const double cardRadius = 22;
  static const double cardBorderWidth = 0.8;
  static const double footerHeight = 56;
  static const double screenHPadding = 14;
  static const double cardGap = 14;

  static TextStyle adhkarText(
    AdhkarPalette p, {
    required double fontSize,
    required bool completed,
    String fontFamily = arabicFontFamily,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: fontSize,
    height: 1.7,
    fontWeight: FontWeight.w500,
    color: completed
        ? p.textPrimary.withValues(alpha: 190 / 255)
        : p.textPrimary,
  );

  /// The small, faded opening line raised toward the top of the card.
  static TextStyle prefix(
    AdhkarPalette p, {
    String fontFamily = arabicFontFamily,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 13.5,
    height: 1.5,
    fontWeight: FontWeight.w500,
    color: p.textMuted.withValues(alpha: 0.72),
  );

  /// The reference under the dhikr (e.g. «آية الكرسى - البقرة 255»).
  static TextStyle reference(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 11.5,
    height: 1.45,
    fontWeight: FontWeight.w600,
    color: p.softGold.withValues(alpha: 0.8),
  );

  /// The virtue/guidance note under the dhikr, smaller and faded.
  static TextStyle note(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 12,
    height: 1.55,
    fontWeight: FontWeight.w400,
    color: p.textMuted.withValues(alpha: 0.86),
  );

  static TextStyle title(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 34,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: p.textPrimary,
  );

  static TextStyle subtitle(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 15,
    height: 1.4,
    color: p.softGold,
  );

  static TextStyle footerLabel(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: p.textPrimary,
  );

  static TextStyle footerCount(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: p.softGold,
  );

  static TextStyle footerTotal(AdhkarPalette p) => TextStyle(
    fontFamily: uiFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 13,
    color: p.textMuted,
  );
}
