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
  AdhkarFontOption(family: AdhkarStyles.arabicFontFamily, label: 'أميري'),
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
