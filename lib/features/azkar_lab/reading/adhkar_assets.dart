/// The approved artwork the reading screen expects, and whether this checkout
/// carries it.
///
/// The delivery package's four card PNGs are **not** in this repository yet.
/// The screen therefore renders its card ground, border, text and footer
/// without them, and no `Image.asset` is attempted while [available] is false —
/// so nothing fails and nothing fake is drawn. Dropping the files in at
/// [cardDirectory] and appending that directory to `pubspec.yaml`'s assets,
/// then flipping [available] to true, activates the exact layers the design
/// calls for, with no other change.
library;

/// The reading screen's artwork paths and availability.
abstract final class AdhkarAssets {
  const AdhkarAssets._();

  /// Whether the approved card PNGs are present in this checkout.
  ///
  /// It is `false` on purpose: the delivery package is not in the repository,
  /// and inventing the artwork is forbidden. See the library comment.
  static const bool available = false;

  /// The directory the four card slices belong in.
  static const String cardDirectory = 'assets/adhkar_lab/cards/';

  /// The directory the temporary header art belongs in.
  static const String temporaryDirectory = 'assets/adhkar_lab/temporary/';

  /// The day landscape, layered at the bottom of the card.
  static const String landscapeDay = '${cardDirectory}adhkar_landscape_day.png';

  /// The night landscape.
  static const String landscapeNight =
      '${cardDirectory}adhkar_landscape_night.png';

  /// The day corner ornament, layered at the physical top-left.
  static const String ornamentDay =
      '${cardDirectory}adhkar_corner_ornament_day.png';

  /// The night corner ornament.
  static const String ornamentNight =
      '${cardDirectory}adhkar_corner_ornament_night.png';

  /// A temporary header image, until the production collection art is chosen.
  static const String collectionPlaceholder =
      '${temporaryDirectory}collection_placeholder.png';

  /// The landscape artwork's height for a card of [width].
  static double landscapeHeight(double width) => width * 400 / 1888;

  /// The landscape file for [night].
  static String landscape({required bool night}) =>
      night ? landscapeNight : landscapeDay;

  /// The ornament file for [night].
  static String ornament({required bool night}) =>
      night ? ornamentNight : ornamentDay;
}
