import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';

/// One font bundled in the app that the dhikr text can be set in.
///
/// The picker is built from [kAdhkarFontOptions], so a font added in a future
/// full release appears there by adding one entry here (and bundling the font
/// in `pubspec.yaml`) — no screen changes are needed.
class AdhkarFontOption {
  const AdhkarFontOption({required this.family, required this.label});

  /// The Flutter font family name declared in `pubspec.yaml`.
  final String family;

  /// The name the member reads in the picker.
  final String label;
}

/// The bundled adhkar text fonts, in picker order. The first is the default.
const List<AdhkarFontOption> kAdhkarFontOptions = <AdhkarFontOption>[
  AdhkarFontOption(family: AdhkarStyles.arabicFontFamily, label: 'خطوة 1'),
  AdhkarFontOption(family: 'DroidNaskhShiftAlt', label: 'خطوة 2'),
  AdhkarFontOption(family: 'NotoNaskhArabic', label: 'خطوة 3'),
  AdhkarFontOption(family: 'ScheherazadeNew', label: 'خطوة 4'),
  AdhkarFontOption(family: 'Lateef', label: 'خطوة 5'),
  AdhkarFontOption(family: 'Amiri', label: 'خطوة 6'),
  AdhkarFontOption(family: 'ArefRuqaa', label: 'خطوة 7'),
  AdhkarFontOption(family: 'ReemKufi', label: 'خطوة 8'),
  AdhkarFontOption(family: 'ElMessiri', label: 'خطوة 9'),
  AdhkarFontOption(family: 'Tajawal', label: 'خطوة 10'),
  AdhkarFontOption(family: 'Almarai', label: 'خطوة 11'),
  AdhkarFontOption(family: 'Cairo', label: 'خطوة 12'),
  AdhkarFontOption(family: 'Mirza', label: 'خطوة 13'),
  AdhkarFontOption(family: 'NotoKufiArabic', label: 'خطوة 14'),
  AdhkarFontOption(family: 'NotoSansArabic', label: 'خطوة 15'),
  AdhkarFontOption(family: 'Rakkas', label: 'خطوة 16'),
  AdhkarFontOption(family: 'Lalezar', label: 'خطوة 17'),
  AdhkarFontOption(family: 'Harmattan', label: 'خطوة 18'),
  AdhkarFontOption(family: 'Changa', label: 'خطوة 19'),
  AdhkarFontOption(family: 'ReadexPro', label: 'خطوة 20'),
  AdhkarFontOption(family: 'Kufam', label: 'خطوة 21'),
  AdhkarFontOption(family: AdhkarStyles.uiFontFamily, label: 'خطوة 22'),
];

/// Resolves a stored family to a bundled option, or the default when the
/// saved family is no longer bundled.
AdhkarFontOption adhkarFontOptionFor(String? family) {
  for (final option in kAdhkarFontOptions) {
    if (option.family == family) return option;
  }
  return kAdhkarFontOptions.first;
}
