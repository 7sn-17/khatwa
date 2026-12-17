/// The reading screen's one colour vocabulary.
///
/// Every value is derived from the active [KhatwaTokens], so the screen follows
/// the app's light and dark identities and never hard-codes a palette. A widget
/// asks here by role — never by colour name — and nothing outside this file
/// names a raw colour.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The reading screen's colours, by role.
abstract final class AdhkarColors {
  const AdhkarColors._();

  /// The page's ground.
  static Color ground(KhatwaTokens t) => t.bg;

  /// A card's ground.
  static Color card(KhatwaTokens t) => t.card;

  /// A completed card's ground: the same card, a touch darker.
  static Color cardDone(KhatwaTokens t) =>
      Color.alphaBlend(t.ink.withValues(alpha: 0.05), t.card);

  /// A card's thin border.
  static Color border(KhatwaTokens t) => t.gold.withValues(alpha: 0.45);

  /// A completed card's solid gold border.
  static Color borderDone(KhatwaTokens t) => t.gold;

  /// The remembrance text.
  static Color text(KhatwaTokens t) => t.ink;

  /// The remembrance text once its card is complete.
  static Color textDone(KhatwaTokens t) => t.ink.withValues(alpha: 0.62);

  /// Secondary copy: labels, the progress line's count.
  static Color muted(KhatwaTokens t) => t.muted;

  /// Gold, for the completion mark and the ornament.
  static Color gold(KhatwaTokens t) => t.gold;

  /// Gold that reads as text on the current ground.
  static Color goldText(KhatwaTokens t) => t.goldText;

  /// The footer's hairline and the footer halves' divider.
  static Color divider(KhatwaTokens t) => t.line;

  /// The footer's own wash: the app's strip identity in each mode.
  static Color footer(KhatwaTokens t) =>
      t.isDark ? t.card2 : t.card2.withValues(alpha: 0.65);

  /// The progress bar's filled track.
  static Color progressFill(KhatwaTokens t) => t.pri;

  /// The progress bar's empty track.
  static Color progressTrack(KhatwaTokens t) => t.card2;

  /// The header's scrim, over the artwork.
  static Color headerScrim(KhatwaTokens t) => t.hero;

  /// The header's type, over the artwork: always the dark set.
  static Color headerInk(KhatwaTokens t) => KhatwaTokens.dark.ink;

  /// The header's supporting type, over the artwork: always the dark set.
  static Color headerMuted(KhatwaTokens t) => KhatwaTokens.dark.muted;
}
