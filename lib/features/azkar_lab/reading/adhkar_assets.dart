import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';

/// Asset paths + measured proportions of the supplied artwork slices.
/// Source: 1000146588.png (1918x820 RGBA) sliced inside its gold frame.
abstract final class AdhkarAssets {
  const AdhkarAssets._();

  static const String _cards = 'assets/adhkar_lab/cards';

  static String cornerOrnament(AdhkarVariant v) => v == AdhkarVariant.day
      ? '$_cards/adhkar_corner_ornament_day.png'
      : '$_cards/adhkar_corner_ornament_night.png';

  static String landscape(AdhkarVariant v) => v == AdhkarVariant.day
      ? '$_cards/adhkar_landscape_day.png'
      : '$_cards/adhkar_landscape_night.png';

  /// TEMPORARY. Replace with the production collection artwork.
  static const String collectionPlaceholder =
      'assets/adhkar_lab/temporary/collection_placeholder.png';

  /// landscape slice is 1888x400 -> height = width * ratio
  static const double landscapeHeightRatio = 400 / 1888;

  /// ornament slice is 284x257; displayed at this fraction of card width.
  static const double ornamentWidthFactor = 0.18;
  static const double ornamentAspect = 284 / 257;
}
