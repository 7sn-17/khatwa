import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The geometry and the photo-overlay palette the Adhkar screen shares across
/// its own widgets.
///
/// It is one small class rather than magic numbers repeated in the hero, the
/// cards and the strip, so a change to the card's height or the hairline's
/// alpha cannot drift between them. Nothing here is a *new design token*:
/// `design_tokens.dart` stays untouched, and every colour that follows the
/// active theme is still read through `KhatwaTokens.of(context)`.
abstract final class AdhkarStyle {
  const AdhkarStyle._();

  /// The palette for text and scrims that sit **on top of the owner's photos**.
  ///
  /// It is deliberately the dark token set and deliberately not
  /// `KhatwaTokens.of(context)`: the photos are dark, so their overlay text
  /// must stay light and their scrims dark **in light theme too**. Referenced
  /// as tokens — never as hex.
  static const KhatwaTokens overlay = KhatwaTokens.dark;

  /// The hero card's height.
  static const double heroHeight = 190;

  /// A category card's height — also the grid's `mainAxisExtent`.
  static const double cardHeight = 156;

  /// The height of a card's footer strip.
  static const double footerHeight = 44;

  /// The gap between the grid's two columns and between its rows.
  static const double gridGap = 12;

  /// The diameter of the circular category badge on a card.
  static const double badgeSize = 34;

  /// The diameter of the gold chevron disc in a card footer.
  static const double chevronSize = 28;

  /// The alpha of the gold hairline drawn around a photo card and the hero.
  static const double photoBorderAlpha = 0.28;

  /// The fraction of a card's height, from the bottom, that its scrims cover.
  ///
  /// A card's photo is **untouched above this band** (owner, 2026-12-16): the
  /// darkening exists to carry the title, its promise and the footer, not to
  /// tint the picture. The band's top edge sits above the text block, which is
  /// anchored `footerHeight + 8` from the card's bottom.
  static const double cardScrimFactor = 0.6;

  /// The fill behind a card's footer strip (the count row).
  ///
  /// The strip is a **container**, not text lying on the artwork, so it follows
  /// the app's identity rather than the photo: the Morning sage in light, the
  /// Evening deep green in dark (owner, 2026-12-17). One rule for all six
  /// cards, and never the warm scrim that read as brown over a sunrise. White
  /// type keeps 4.2:1 on the sage and 12:1 on the deep green, and the gold disc
  /// is unchanged on both.
  static Color footerFill(BuildContext context) =>
      KhatwaTokens.of(context).isDark
      ? KhatwaColors.stripDark
      : KhatwaColors.stripLight;
}
