import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Day = the day card artwork, Night = the night card artwork. The variant is
/// **artwork only**; every colour comes from the app's own theme.
enum AdhkarVariant { day, night }

/// The reading screen's colours, derived from the active [KhatwaTokens].
///
/// The delivery shipped its own deep-emerald/teal palettes; the owner asked for
/// one Khatwa identity, so this class now only *names* the roles and maps each
/// one onto the production token set. The photo header keeps a dark scrim (the
/// photos are dark, so text over them stays light in both themes), but no
/// second colour family exists.
class AdhkarPalette {
  const AdhkarPalette({
    required this.background,
    required this.card,
    required this.cardCompleted,
    required this.footer,
    required this.gold,
    required this.softGold,
    required this.goldHairline,
    required this.textPrimary,
    required this.textMuted,
    required this.divider,
    required this.progressTrack,
    required this.progressFill,
    required this.barSurface,
    required this.checkFill,
    required this.checkIcon,
    required this.headerScrim,
    required this.shadow,
  });

  factory AdhkarPalette.fromTokens(KhatwaTokens t) => AdhkarPalette(
    background: t.bg,
    card: t.card,
    cardCompleted: t.card2,
    footer: t.soft,
    gold: t.gold,
    softGold: t.goldText,
    goldHairline: t.gold2,
    textPrimary: t.ink,
    textMuted: t.muted,
    divider: t.line,
    progressTrack: t.soft,
    progressFill: t.pri,
    barSurface: t.card,
    checkFill: t.gold,
    checkIcon: t.bg,
    headerScrim: KhatwaTokens.dark.bg,
    shadow: t.shadow,
  );

  /// The overlay palette for text sitting on the owner's photographs. It is
  /// deliberately the dark token set in both themes, and it is still a
  /// production token set — never a new palette.
  static final AdhkarPalette overlay = AdhkarPalette.fromTokens(
    KhatwaTokens.dark,
  );

  final Color background;
  final Color card;
  final Color cardCompleted;
  final Color footer;
  final Color gold;
  final Color softGold;
  final Color goldHairline; // very thin card border
  final Color textPrimary;
  final Color textMuted;
  final Color divider;
  final Color progressTrack;
  final Color progressFill;
  final Color barSurface;
  final Color checkFill;
  final Color checkIcon;
  final Color headerScrim;
  final Color shadow;
}
