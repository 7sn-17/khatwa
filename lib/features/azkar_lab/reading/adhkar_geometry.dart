/// The reading screen's shared geometry, so every widget agrees on the same
/// numbers instead of repeating them.
library;

/// The reading screen's fixed measurements.
abstract final class AdhkarGeometry {
  const AdhkarGeometry._();

  /// The card's corner radius.
  static const double cardRadius = 22;

  /// The artwork's clip radius: the card radius minus its one-pixel border.
  static const double innerRadius = cardRadius - 1;

  /// The space between two cards.
  static const double cardGap = 14;

  /// The page's horizontal inset.
  static const double pageInset = 14;

  /// The card's own thin border.
  static const double borderWidth = 0.8;

  /// The completed card's border.
  static const double borderWidthDone = 1.2;

  /// The text's inset from the physical start and end edges.
  static const double textSide = 44;

  /// The text's inset from the card's top edge.
  static const double textTop = 30;

  /// The footer's height.
  static const double footerHeight = 56;

  /// The smallest the dhikr text may be.
  static const double fontMin = 20;

  /// The largest the dhikr text may be.
  static const double fontMax = 40;

  /// The starting dhikr text size.
  static const double fontDefault = 26;

  /// How much one press of the font control moves the size.
  static const double fontStep = 2;

  /// The bottom bar's height, above the safe area.
  static const double barHeight = 66;

  /// The completion mark's diameter.
  static const double markSize = 30;

  /// The header's own height, before the status bar.
  static const double headerHeight = 190;

  /// The ornament's width, as a fraction of the card's width.
  static const double ornamentWidthFactor = 0.18;

  /// The landscape artwork's opacity.
  static const double landscapeOpacity = 0.6;

  /// The landscape artwork's opacity once the card is complete.
  static const double landscapeOpacityDone = 0.45;

  /// The ornament's opacity.
  static const double ornamentOpacity = 0.85;

  /// How much of the landscape's height the text keeps clear at its bottom.
  static const double landscapeTextClearance = 0.45;
}
