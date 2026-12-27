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
  AdhkarFontOption(family: AdhkarStyles.arabicFontFamily, label: 'مهند'),
  AdhkarFontOption(family: 'DroidNaskhShiftAlt', label: 'درويد نسخ'),
  AdhkarFontOption(family: 'NotoNaskhArabic', label: 'نوتو نسخ'),
  AdhkarFontOption(family: 'ScheherazadeNew', label: 'شهرزاد'),
  AdhkarFontOption(family: 'Lateef', label: 'لطيف'),
  AdhkarFontOption(family: 'Amiri', label: 'أميري'),
  AdhkarFontOption(family: 'ArefRuqaa', label: 'عارف رقعة'),
  AdhkarFontOption(family: 'ReemKufi', label: 'ريم كوفي'),
  AdhkarFontOption(family: 'ElMessiri', label: 'المسيري'),
  AdhkarFontOption(family: 'Tajawal', label: 'تجوال'),
  AdhkarFontOption(family: 'Almarai', label: 'المراعي'),
  AdhkarFontOption(family: 'Cairo', label: 'القاهرة'),
  AdhkarFontOption(family: 'Mirza', label: 'ميرزا'),
  AdhkarFontOption(family: 'NotoKufiArabic', label: 'نوتو كوفي'),
  AdhkarFontOption(family: 'NotoSansArabic', label: 'نوتو سانس'),
  AdhkarFontOption(family: 'Rakkas', label: 'رقّاص'),
  AdhkarFontOption(family: 'Lalezar', label: 'لاله زار'),
  AdhkarFontOption(family: 'Harmattan', label: 'هرمتان'),
  AdhkarFontOption(family: 'Changa', label: 'تشانغا'),
  AdhkarFontOption(family: 'ReadexPro', label: 'ريدكس'),
  AdhkarFontOption(family: 'Kufam', label: 'كوفم'),
  AdhkarFontOption(family: AdhkarStyles.uiFontFamily, label: 'خطوة'),
];

/// Resolves a stored family to a bundled option, or the default when the
/// saved family is no longer bundled.
AdhkarFontOption adhkarFontOptionFor(String? family) {
  for (final option in kAdhkarFontOptions) {
    if (option.family == family) return option;
  }
  return kAdhkarFontOptions.first;
}
