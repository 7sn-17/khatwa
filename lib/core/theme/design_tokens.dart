import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:material_ui/material_ui.dart';

/// The approved Khatwa design system, transcribed from the prototype's
/// `:root` and `[data-theme="dark"]` blocks.
///
/// This is the single source of truth for colour, radius, spacing and motion.
/// Widgets must read it through `Theme.of(context)` (see [KhatwaTokens.of]) and
/// never hardcode a hex value, so light and dark stay in lockstep.
///
/// Values marked *(later override)* are the ones a later rule in the prototype
/// wins with — the flat emerald look, not the earlier gradients.
@immutable
class KhatwaTokens extends ThemeExtension<KhatwaTokens> {
  /// Creates a token set.
  const KhatwaTokens({
    required this.bg,
    required this.card,
    required this.card2,
    required this.ink,
    required this.muted,
    required this.pri,
    required this.hero,
    required this.gold,
    required this.gold2,
    required this.goldSoft,
    required this.goldText,
    required this.line,
    required this.soft,
    required this.ok,
    required this.warn,
    required this.danger,
    required this.accent,
    required this.sicBlueBg,
    required this.sicBlueFg,
    required this.sicRoseBg,
    required this.sicRoseFg,
    required this.skyFrom,
    required this.skyTo,
    required this.nightSkyFrom,
    required this.nightSkyTo,
    required this.shadow,
    required this.shadowSoft,
    required this.isDark,
  });

  /// Screen ground.
  final Color bg;

  /// Raised surface (cards, rows, sheets).
  final Color card;

  /// The soft emerald tint used behind icon tiles and chips.
  final Color card2;

  /// Primary text.
  final Color ink;

  /// Secondary text.
  final Color muted;

  /// The single accent for actions and state.
  final Color pri;

  /// The deep emerald used by the login hero and the first-place card.
  final Color hero;

  /// Gold accent.
  final Color gold;

  /// Brighter gold for borders and the dark-mode gold text.
  final Color gold2;

  /// Gold tint behind gold chips.
  final Color goldSoft;

  /// Gold text/icon.
  final Color goldText;

  /// Hairline borders.
  final Color line;

  /// Alias of [card2] (`--soft`), kept for readability at call sites.
  final Color soft;

  /// Success.
  final Color ok;

  /// Warning.
  final Color warn;

  /// Destructive.
  final Color danger;

  /// The bright green used for accents on dark ground (`#4ADE9E`).
  final Color accent;

  /// Icon-tile "blue" tone.
  final Color sicBlueBg;

  /// Icon-tile "blue" glyph colour.
  final Color sicBlueFg;

  /// Icon-tile "rose" tone.
  final Color sicRoseBg;

  /// Icon-tile "rose" glyph colour.
  final Color sicRoseFg;

  /// Day sky gradient start (theme switch track).
  final Color skyFrom;

  /// Day sky gradient end.
  final Color skyTo;

  /// Night sky gradient start.
  final Color nightSkyFrom;

  /// Night sky gradient end.
  final Color nightSkyTo;

  /// Card shadow.
  final Color shadow;

  /// Softer shadow for small surfaces.
  final Color shadowSoft;

  /// Whether this set is the dark one.
  final bool isDark;

  /// The light token set — the **Morning** identity (owner, 2026-12-17).
  ///
  /// One natural green family: a soft green-tinted ground, near-white cards,
  /// sage-tinted chips and hairlines, and the owner's primary green
  /// `#63845F` for actions and accents. Nothing warm is a surface here — the
  /// gold family is the only warm colour, and it is untouched. [hero] stays the
  /// brand emerald because the **native** splash ground is generated from it
  /// (`test/brand_ground_test.dart` holds the two together); it is a deep green
  /// and sits beside the sage, not against it.
  static const KhatwaTokens light = KhatwaTokens(
    bg: Color(0xFFF1F6EC),
    card: Color(0xFFFFFFFF),
    card2: Color(0xFFE5EFDC),
    ink: Color(0xFF12211F),
    muted: Color(0xFF66766F),
    pri: Color(0xFF63845F),
    hero: Color(0xFF0E4F45),
    gold: Color(0xFFC08A2E),
    gold2: Color(0xFFE7C26E),
    goldSoft: Color(0xFFF6E9CC),
    goldText: Color(0xFF7A5412),
    line: Color(0xFFD9E6CE),
    soft: Color(0xFFE5EFDC),
    ok: Color(0xFF1E8E5A),
    warn: Color(0xFFD9822B),
    danger: Color(0xFFC4443B),
    accent: Color(0xFF63845F),
    sicBlueBg: Color(0xFFE3EEF7),
    sicBlueFg: Color(0xFF2F6FA3),
    sicRoseBg: Color(0xFFFBE9E7),
    sicRoseFg: Color(0xFFB04A41),
    skyFrom: Color(0xFFF6E2AC),
    skyTo: Color(0xFFEBCB7E),
    nightSkyFrom: Color(0xFF123B30),
    nightSkyTo: Color(0xFF0B241E),
    shadow: Color(0x0A12211F),
    shadowSoft: Color(0x08000000),
    isDark: false,
  );

  /// The dark token set — the **Evening** identity (owner, 2026-12-17).
  ///
  /// A coordinated deep-green family anchored on the owner's `#123D32`, which
  /// is the raised surface (cards and sheets); the ground sits a step deeper,
  /// chips and hairlines a step lighter, and the action accent stays the bright
  /// mint so it reads on all of them. It is deliberately **not** the Morning
  /// green: the two modes never share a primary. Gold is untouched, and [hero]
  /// stays the brand emerald for the native splash.
  static const KhatwaTokens dark = KhatwaTokens(
    bg: Color(0xFF0B2A22),
    card: Color(0xFF123D32),
    card2: Color(0xFF184A3C),
    ink: Color(0xFFE7F0EC),
    muted: Color(0xFF93A8A0),
    pri: Color(0xFF4CC5A5),
    hero: Color(0xFF0E4F45),
    gold: Color(0xFFC08A2E),
    gold2: Color(0xFFE7C26E),
    goldSoft: Color(0xFF3A2E12),
    goldText: Color(0xFFF0CF86),
    line: Color(0xFF20513F),
    soft: Color(0xFF184A3C),
    ok: Color(0xFF1E8E5A),
    warn: Color(0xFFD9822B),
    danger: Color(0xFFC4443B),
    accent: Color(0xFF4ADE9E),
    sicBlueBg: Color(0xFF173044),
    sicBlueFg: Color(0xFF8FC3E8),
    sicRoseBg: Color(0xFF331A16),
    sicRoseFg: Color(0xFFF0A49C),
    skyFrom: Color(0xFFF6E2AC),
    skyTo: Color(0xFFEBCB7E),
    nightSkyFrom: Color(0xFF123B30),
    nightSkyTo: Color(0xFF0B241E),
    shadow: Color(0x40000000),
    shadowSoft: Color(0x24000000),
    isDark: true,
  );

  /// The active tokens (falls back to light if the extension is missing).
  static KhatwaTokens of(BuildContext context) =>
      Theme.of(context).extension<KhatwaTokens>() ?? light;

  @override
  KhatwaTokens copyWith({
    Color? bg,
    Color? card,
    Color? card2,
    Color? ink,
    Color? muted,
    Color? pri,
    Color? hero,
    Color? gold,
    Color? gold2,
    Color? goldSoft,
    Color? goldText,
    Color? line,
    Color? soft,
    Color? ok,
    Color? warn,
    Color? danger,
    Color? accent,
    Color? sicBlueBg,
    Color? sicBlueFg,
    Color? sicRoseBg,
    Color? sicRoseFg,
    Color? skyFrom,
    Color? skyTo,
    Color? nightSkyFrom,
    Color? nightSkyTo,
    Color? shadow,
    Color? shadowSoft,
    bool? isDark,
  }) => KhatwaTokens(
    bg: bg ?? this.bg,
    card: card ?? this.card,
    card2: card2 ?? this.card2,
    ink: ink ?? this.ink,
    muted: muted ?? this.muted,
    pri: pri ?? this.pri,
    hero: hero ?? this.hero,
    gold: gold ?? this.gold,
    gold2: gold2 ?? this.gold2,
    goldSoft: goldSoft ?? this.goldSoft,
    goldText: goldText ?? this.goldText,
    line: line ?? this.line,
    soft: soft ?? this.soft,
    ok: ok ?? this.ok,
    warn: warn ?? this.warn,
    danger: danger ?? this.danger,
    accent: accent ?? this.accent,
    sicBlueBg: sicBlueBg ?? this.sicBlueBg,
    sicBlueFg: sicBlueFg ?? this.sicBlueFg,
    sicRoseBg: sicRoseBg ?? this.sicRoseBg,
    sicRoseFg: sicRoseFg ?? this.sicRoseFg,
    skyFrom: skyFrom ?? this.skyFrom,
    skyTo: skyTo ?? this.skyTo,
    nightSkyFrom: nightSkyFrom ?? this.nightSkyFrom,
    nightSkyTo: nightSkyTo ?? this.nightSkyTo,
    shadow: shadow ?? this.shadow,
    shadowSoft: shadowSoft ?? this.shadowSoft,
    isDark: isDark ?? this.isDark,
  );

  @override
  KhatwaTokens lerp(ThemeExtension<KhatwaTokens>? other, double t) {
    if (other is! KhatwaTokens) return this;
    return KhatwaTokens(
      bg: Color.lerp(bg, other.bg, t)!,
      card: Color.lerp(card, other.card, t)!,
      card2: Color.lerp(card2, other.card2, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      pri: Color.lerp(pri, other.pri, t)!,
      hero: Color.lerp(hero, other.hero, t)!,
      gold: Color.lerp(gold, other.gold, t)!,
      gold2: Color.lerp(gold2, other.gold2, t)!,
      goldSoft: Color.lerp(goldSoft, other.goldSoft, t)!,
      goldText: Color.lerp(goldText, other.goldText, t)!,
      line: Color.lerp(line, other.line, t)!,
      soft: Color.lerp(soft, other.soft, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      sicBlueBg: Color.lerp(sicBlueBg, other.sicBlueBg, t)!,
      sicBlueFg: Color.lerp(sicBlueFg, other.sicBlueFg, t)!,
      sicRoseBg: Color.lerp(sicRoseBg, other.sicRoseBg, t)!,
      sicRoseFg: Color.lerp(sicRoseFg, other.sicRoseFg, t)!,
      skyFrom: Color.lerp(skyFrom, other.skyFrom, t)!,
      skyTo: Color.lerp(skyTo, other.skyTo, t)!,
      nightSkyFrom: Color.lerp(nightSkyFrom, other.nightSkyFrom, t)!,
      nightSkyTo: Color.lerp(nightSkyTo, other.nightSkyTo, t)!,
      shadow: Color.lerp(shadow, other.shadow, t)!,
      shadowSoft: Color.lerp(shadowSoft, other.shadowSoft, t)!,
      isDark: t < 0.5 ? isDark : other.isDark,
    );
  }
}

/// Corner radii, exactly as the prototype uses them.
abstract final class KhatwaRadii {
  const KhatwaRadii._();

  /// Fully rounded (`999px`): pills, chips, switches, avatars.
  static const double pill = 999;

  /// Small controls: chips (`12px`) and buttons (`14px`).
  static const double chip = 12;

  /// Buttons and icon tiles.
  static const double button = 14;

  /// Cards, row groups, stat strips.
  static const double card = 18;

  /// Larger panels (profile strip, sub-screen panels).
  static const double panel = 20;
}

/// Spacing, taken from the prototype's paddings and gaps.
abstract final class KhatwaSpace {
  const KhatwaSpace._();

  /// Horizontal page padding (`20px`).
  static const double page = 20;

  /// Top page padding (`10px`).
  static const double pageTop = 10;

  /// Bottom padding of a sub-screen (`34px`, no floating bar).
  static const double subBottom = 34;

  /// Gap inside rows (`12px`).
  static const double row = 12;

  /// Row vertical padding (`15px`).
  static const double rowY = 15;

  /// Row horizontal padding (`16px`).
  static const double rowX = 16;

  /// Minimum row height (`64px`) — comfortably above the 48 dp target.
  static const double rowMin = 64;

  /// Card inner padding (`14px`).
  static const double card = 14;

  /// Section label margin (`18px 4px 7px`).
  static const double labelTop = 18;

  /// Section label side inset (`4px`).
  static const double labelX = 4;

  /// Section label bottom margin (`7px`).
  static const double labelBottom = 7;
}

/// Motion: durations and the press scale used across the design.
abstract final class KhatwaMotion {
  const KhatwaMotion._();

  /// View/appearance transitions (`~250ms`).
  static const Duration view = Duration(milliseconds: 250);

  /// Control transitions (`~200ms`).
  static const Duration control = Duration(milliseconds: 200);

  /// Quick press feedback (`~130ms`).
  static const Duration press = Duration(milliseconds: 130);

  /// The theme switch crossfade (`~300ms`).
  static const Duration themeSwitch = Duration(milliseconds: 300);

  /// Press scale for buttons (`0.97`).
  static const double pressScaleButton = 0.97;

  /// Press scale for wide tappable strips (`0.985`).
  static const double pressScaleStrip = 0.985;

  /// Press scale for the theme switch (`0.96`).
  static const double pressScaleSwitch = 0.96;
}

/// Scales a design size with `flutter_screenutil`.
///
/// `.sp` throws before `ScreenUtilInit` is mounted — the bootstrap/error
/// screens and widget tests build the theme outside it — so a token style
/// degrades to its design pixel size instead of taking the app down.
double _sp(num value) {
  try {
    return value.sp;
  } on Object {
    return value.toDouble();
  }
}

/// Type styles for the design's exact roles, scaled with the app's
/// `flutter_screenutil` design size so a screen looks the same on any phone.
abstract final class KhatwaText {
  const KhatwaText._();

  /// The one UI family (`IBM Plex Sans Arabic`).
  static const String family = 'IBM Plex Sans Arabic';

  /// Sub-screen title (`24px / 700`).
  static TextStyle screenTitle(Color color) => TextStyle(
    fontSize: _sp(24),
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.2,
  );

  /// Sub-screen subtitle (`12px`, muted).
  static TextStyle screenSub(Color color) =>
      TextStyle(fontSize: _sp(12), color: color, height: 1.35);

  /// Section label above a row group (`12px / 700`, muted).
  static TextStyle sectionLabel(Color color) =>
      TextStyle(fontSize: _sp(12), fontWeight: FontWeight.w700, color: color);

  /// A setting row's title (`14.5px / 600`).
  static TextStyle rowTitle(Color color) => TextStyle(
    fontSize: _sp(14.5),
    fontWeight: FontWeight.w600,
    color: color,
    height: 1.25,
  );

  /// A setting row's subtitle (`12px`, muted).
  static TextStyle rowSub(Color color) =>
      TextStyle(fontSize: _sp(12), color: color, height: 1.3);

  /// A row's trailing value pill (`11.5px / 700`).
  static TextStyle rowValue(Color color) => TextStyle(
    fontSize: _sp(11.5),
    fontWeight: FontWeight.w700,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// The profile strip's name (`16.5px / 800`).
  static TextStyle profileName(Color color) => TextStyle(
    fontSize: _sp(16.5),
    fontWeight: FontWeight.w800,
    color: color,
    height: 1.2,
  );

  /// The profile strip's email (`12px`, muted, LTR).
  static TextStyle profileMail(Color color) =>
      TextStyle(fontSize: _sp(12), color: color, height: 1.3);

  /// The streak chip (`12px / 800`).
  static TextStyle streakChip(Color color) => TextStyle(
    fontSize: _sp(12),
    fontWeight: FontWeight.w800,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// A quick-stat number (`17px`, tabular).
  static TextStyle statNumber(Color color) => TextStyle(
    fontSize: _sp(17),
    fontWeight: FontWeight.w700,
    color: color,
    fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
  );

  /// A quick-stat caption (`11px`, muted).
  static TextStyle statLabel(Color color) =>
      TextStyle(fontSize: _sp(11), color: color);

  /// An appearance row's title (`15px`).
  static TextStyle appearanceTitle(Color color) =>
      TextStyle(fontSize: _sp(15), fontWeight: FontWeight.w600, color: color);

  /// An appearance row's subtitle (`12.5px`, muted).
  static TextStyle appearanceSub(Color color) =>
      TextStyle(fontSize: _sp(12.5), color: color);

  /// A dialog title (`19px / 700`).
  static TextStyle dialogTitle(Color color) => TextStyle(
    fontSize: _sp(19),
    fontWeight: FontWeight.w700,
    color: color,
    height: 1.25,
  );

  /// A body sentence (`13.5px`).
  static TextStyle body(Color color) =>
      TextStyle(fontSize: _sp(13.5), color: color, height: 1.6);

  /// A small meta line (`11.5px`, muted).
  static TextStyle meta(Color color) =>
      TextStyle(fontSize: _sp(11.5), color: color, height: 1.4);
}
