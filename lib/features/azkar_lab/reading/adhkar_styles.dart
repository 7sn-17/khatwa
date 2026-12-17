import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:material_ui/material_ui.dart';

abstract final class AdhkarStyles {
  const AdhkarStyles._();

  /// No font is bundled. Fallbacks are Android system Arabic faces.
  /// To use a bundled face (e.g. Amiri / Noto Naskh Arabic) set it here once.
  static const String? arabicFontFamily = null;
  static const List<String> arabicFallback = [
    'Noto Naskh Arabic',
    'Droid Arabic Naskh',
    'Roboto',
  ];

  static const double minFontSize = 20;
  static const double maxFontSize = 40;
  static const double defaultFontSize = 26;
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
  }) => TextStyle(
    fontFamily: arabicFontFamily,
    fontFamilyFallback: arabicFallback,
    fontSize: fontSize,
    height: 1.95, // room for tashkeel
    fontWeight: FontWeight.w500,
    color: completed
        ? p.textPrimary.withValues(alpha: 200 / 255)
        : p.textPrimary,
  );

  static TextStyle title(AdhkarPalette p) => TextStyle(
    fontFamilyFallback: arabicFallback,
    fontSize: 34,
    height: 1.3,
    fontWeight: FontWeight.w700,
    color: p.textPrimary,
  );

  static TextStyle subtitle(AdhkarPalette p) => TextStyle(
    fontFamilyFallback: arabicFallback,
    fontSize: 15,
    height: 1.4,
    color: p.softGold,
  );

  static TextStyle footerLabel(AdhkarPalette p) => TextStyle(
    fontFamilyFallback: arabicFallback,
    fontSize: 15,
    fontWeight: FontWeight.w600,
    color: p.textPrimary,
  );

  static TextStyle footerCount(AdhkarPalette p) => TextStyle(
    fontFamilyFallback: arabicFallback,
    fontSize: 16,
    fontWeight: FontWeight.w700,
    color: p.softGold,
  );

  static TextStyle footerTotal(AdhkarPalette p) => TextStyle(
    fontFamilyFallback: arabicFallback,
    fontSize: 13,
    color: p.textMuted,
  );
}
