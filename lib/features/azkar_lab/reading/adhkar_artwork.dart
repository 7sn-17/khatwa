/// The two artwork layers of a card, and their honest absence.
///
/// The approved PNGs are not in this checkout (see [AdhkarAssets]). While they
/// are missing these widgets render nothing at all — never a substitute image
/// and never a broken-asset box — so the card is judged on its own ground,
/// type and footer. With [AdhkarAssets.available] on and the files present,
/// the layers are exactly the ones the design specifies: `fitWidth`, never
/// `fill` or `cover`, bottom-centred for the landscape and top-left for
/// the ornament.
library;

import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:material_ui/material_ui.dart';

/// The landscape slice at the bottom of a card.
class AdhkarLandscape extends StatelessWidget {
  /// Creates the landscape layer for a card of [width].
  const AdhkarLandscape({
    required this.width,
    required this.isNight,
    required this.completed,
    super.key,
  });

  /// The card's width.
  final double width;

  /// Whether the night artwork is used.
  final bool isNight;

  /// Whether the card is complete, which dims the artwork.
  final bool completed;

  @override
  Widget build(BuildContext context) {
    if (!AdhkarAssets.available) return const SizedBox.shrink();
    return IgnorePointer(
      child: Opacity(
        opacity: completed
            ? AdhkarGeometry.landscapeOpacityDone
            : AdhkarGeometry.landscapeOpacity,
        child: SizedBox(
          width: width,
          height: AdhkarAssets.landscapeHeight(width),
          child: Image.asset(
            AdhkarAssets.landscape(night: isNight),
            fit: BoxFit.fitWidth,
            alignment: Alignment.bottomCenter,
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}

/// The gold lattice at the card's physical top-left.
class AdhkarOrnament extends StatelessWidget {
  /// Creates the ornament layer for a card of [cardWidth].
  const AdhkarOrnament({
    required this.cardWidth,
    required this.isNight,
    super.key,
  });

  /// The card's width; the ornament is a fraction of it.
  final double cardWidth;

  /// Whether the night artwork is used.
  final bool isNight;

  @override
  Widget build(BuildContext context) {
    if (!AdhkarAssets.available) return const SizedBox.shrink();
    return IgnorePointer(
      child: Opacity(
        opacity: AdhkarGeometry.ornamentOpacity,
        child: Image.asset(
          AdhkarAssets.ornament(night: isNight),
          width: cardWidth * AdhkarGeometry.ornamentWidthFactor,
          fit: BoxFit.fitWidth,
          alignment: Alignment.topLeft,
          errorBuilder: (context, error, stack) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
