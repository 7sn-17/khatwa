import 'package:material_ui/material_ui.dart';

/// Day = deep forest/emerald, Night = deep teal. Same composition, tonal shift.
enum AdhkarVariant { day, night }

/// Centralised colour system for the Adhkar reading screen.
/// Change values here only; no widget hard-codes a colour.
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
  });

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

  static const AdhkarPalette day = AdhkarPalette(
    background: Color(0xFF062820),
    card: Color(0xFF0C3A2F),
    cardCompleted: Color(0xFF0A3329),
    footer: Color(0xFF083128),
    gold: Color(0xFFC9A44C),
    softGold: Color(0xFFE2CB8E),
    goldHairline: Color(0xFFB8964A),
    textPrimary: Color(0xFFF4ECD6),
    textMuted: Color(0xFFA7C2B4),
    divider: Color(0x59C9A44C),
    progressTrack: Color(0xFF0F4538),
    progressFill: Color(0xFFD1B160),
    barSurface: Color(0xFF0A3329),
    checkFill: Color(0xFFD9BF7A),
    checkIcon: Color(0xFF062820),
    headerScrim: Color(0xFF062820),
  );

  static const AdhkarPalette night = AdhkarPalette(
    background: Color(0xFF041A19),
    card: Color(0xFF08302F),
    cardCompleted: Color(0xFF072928),
    footer: Color(0xFF062624),
    gold: Color(0xFFB8964A),
    softGold: Color(0xFFD2BC82),
    goldHairline: Color(0xFFA38442),
    textPrimary: Color(0xFFE9E3CF),
    textMuted: Color(0xFF8FB0A7),
    divider: Color(0x4DB8964A),
    progressTrack: Color(0xFF0B3836),
    progressFill: Color(0xFFC2A55D),
    barSurface: Color(0xFF072927),
    checkFill: Color(0xFFCBB475),
    checkIcon: Color(0xFF041A19),
    headerScrim: Color(0xFF041A19),
  );

  static AdhkarPalette of(AdhkarVariant v) =>
      v == AdhkarVariant.day ? day : night;
}
