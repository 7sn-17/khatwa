import 'package:icon_monks/icon_monks.dart';
import 'package:material_ui/material_ui.dart';

/// The Adhkar screen's icon family, and the **only** file in the app that
/// imports `icon_monks`.
///
/// Keeping the import here means a screen widget asks for
/// [AdhkarIcons.morning] and never for `IconMonks.sunHorizon`: the family can
/// change, or the mapping can move, without touching a single screen. It is the
/// same shape as `Lu` (`lu_icons.dart`) for the Lucide set.
///
/// Only the **regular** weight is used, through the const shorthand
/// (`IconMonks.sunHorizon`). `IconMonks.fill.*` / `IconMonks.bold.*` resolves
/// against a different font family and would bundle a second ~1 MB font; the
/// shorthand glyphs are the ones `--tree-shake-icons` can drop when unused.
///
/// **The supplication glyph.** [duas] is `IconMonks.hands` — two open hands
/// raised side by side, palms open, fingers up: the closest glyph Icon Monks
/// ships to the 🤲 shape. `handsPraying` was rejected (it renders as a
/// pressed-palms steeple, not open palms) and every pointing-hand glyph
/// (`handPointing*`, an index finger) is forbidden by the design. Icon Monks
/// has **no exact cupped-palms 🤲 glyph**; an exact one would need an
/// owner-supplied SVG. See `docs/adhkar-screen.md` → *Icons*.
abstract final class AdhkarIcons {
  const AdhkarIcons._();

  /// «مجموعات الأذكار» — the section label's grid mark.
  static const IconData categories = IconMonks.squaresFour;

  /// The morning category badge.
  static const IconData morning = IconMonks.sunHorizon;

  /// The evening category badge.
  static const IconData evening = IconMonks.moonStars;

  /// The sleep category badge.
  static const IconData sleep = IconMonks.bed;

  /// The prayer category badge.
  static const IconData afterPrayer = IconMonks.mosque;

  /// The misc category badge.
  static const IconData misc = IconMonks.star;

  /// The supplication category badge: open raised hands ([IconMonks.hands]).
  static const IconData duas = IconMonks.hands;

  /// The count row's mark on a category footer.
  static const IconData count = IconMonks.listBullets;

  /// A card footer's forward chevron — the *left*-pointing caret, which is the
  /// forward direction in RTL.
  static const IconData chevron = IconMonks.caretLeft;

  /// The «عرض الكل» chip's trailing arrow (left-pointing, forward in RTL).
  static const IconData viewAll = IconMonks.arrowLeft;

  /// The reminder strip's mark.
  static const IconData reminder = IconMonks.lightbulb;
}
