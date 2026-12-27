import 'dart:math' as math;

import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AdhkarStyles {
  const AdhkarStyles._();

  /// The default dhikr text and prefix face: the exact Athkari 4.0.10 reading
  /// font (file `muhannad_font.ttf`, internal family Droid Naskh Shift Alt,
  /// Apache 2.0 per its name table). The picker keeps every previously bundled
  /// face and adds more free Arabic faces; references, notes and counters stay
  /// in the UI family below.
  static const String arabicFontFamily = 'Muhannad';

  /// The AOSP Droid Naskh Shift Alt face kept as a separate picker option.
  static const String legacyNaskhFamily = 'DroidNaskhShiftAlt';

  /// Whether [fontFamily] is the Athkari default whose card metrics are
  /// replicated (weight 400, line-height 1.6, justified main text, derived
  /// prefix/note sizes).
  static bool isAthkariDefault(String fontFamily) =>
      fontFamily == arabicFontFamily;

  /// Prefix size for the current body size: Athkari's
  /// `max(12, round(0.4 * (size - 20) + 14))` for the default face, else the
  /// existing 13.5.
  static double prefixSizeFor(double bodySize, String fontFamily) =>
      isAthkariDefault(fontFamily)
      ? math.max(12, (0.4 * (bodySize - 20) + 14).roundToDouble())
      : 13.5;

  /// Note size: Athkari's `max(11, round(0.3 * (size - 20) + 12))` for the
  /// default face, else the existing 12.
  static double noteSizeFor(double bodySize, String fontFamily) =>
      isAthkariDefault(fontFamily)
      ? math.max(11, (0.3 * (bodySize - 20) + 12).roundToDouble())
      : 12;

  /// Athkari's card text is justified; the other faces keep centre alignment.
  static TextAlign alignmentFor(String fontFamily) =>
      isAthkariDefault(fontFamily) ? TextAlign.justify : TextAlign.center;

  /// The app's one UI family, used for the small reference/note lines.
  static const String uiFontFamily = 'IBM Plex Sans Arabic';

  static const List<String> arabicFallback = [
    'DroidNaskhShiftAlt',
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
  }) {
    final athkari = isAthkariDefault(fontFamily);
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: arabicFallback,
      fontSize: fontSize,
      height: athkari ? 1.6 : 1.7,
      fontWeight: athkari ? FontWeight.w400 : FontWeight.w500,
      color: completed
          ? p.textPrimary.withValues(alpha: 190 / 255)
          : p.textPrimary,
    );
  }

  /// The small, faded opening line raised toward the top of the card.
  static TextStyle prefix(
    AdhkarPalette p, {
    String fontFamily = arabicFontFamily,
    double? fontSize,
  }) {
    final athkari = isAthkariDefault(fontFamily);
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: arabicFallback,
      fontSize: fontSize ?? (athkari ? 14.0 : 13.5),
      height: athkari ? null : 1.5,
      fontWeight: athkari ? FontWeight.w400 : FontWeight.w500,
      color: p.textMuted.withValues(alpha: 0.72),
    );
  }

  /// The reference under the dhikr (e.g. «آية الكرسى - البقرة 255»).
  /// Follows the chosen reading font so the verse/surah name changes with it.
  static TextStyle reference(
    AdhkarPalette p, {
    String fontFamily = arabicFontFamily,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: 11.5,
    height: 1.45,
    fontWeight: FontWeight.w600,
    color: p.softGold.withValues(alpha: 0.8),
  );

  /// The virtue/guidance note under the dhikr, smaller and faded. Follows
  /// the chosen reading font as well.
  static TextStyle note(
    AdhkarPalette p, {
    double? fontSize,
    String fontFamily = arabicFontFamily,
  }) => TextStyle(
    fontFamily: fontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: fontSize ?? 12.0,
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
