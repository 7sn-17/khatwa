import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// One reader-only mushaf theme.
///
/// The sixteen approved themes recolour only the mushaf reader — its paper,
/// ink, page header/footer and chrome surface. They never touch the app's own
/// light/dark theme. The colour values are the approved preview's own.
@immutable
class ReaderTheme {
  /// Creates a reader theme.
  const ReaderTheme({
    required this.id,
    required this.bg,
    required this.ink,
    required this.accent,
    required this.glassDark,
  });

  /// The stable id persisted on the device.
  final String id;

  /// The paper's top-to-bottom gradient (two stops).
  final List<Color> bg;

  /// The page ink.
  final Color ink;

  /// The page header/footer underline and chrome accent.
  final Color accent;

  /// Whether the reader's chrome glass uses the dark tint.
  final bool glassDark;

  /// Whether this theme is dark.
  bool get isDark => glassDark;

  /// The paper's top colour.
  Color get paper => bg.first;

  /// The theme's name in the app's own language.
  String label(AppLocalizations l10n) => switch (id) {
    'light' => l10n.readerThemeLight,
    'cream' => l10n.readerThemeCream,
    'sand' => l10n.readerThemeSand,
    'rose' => l10n.readerThemeRose,
    'green' => l10n.readerThemeGreen,
    'olive' => l10n.readerThemeOlive,
    'sea' => l10n.readerThemeSea,
    'paper_brown' => l10n.readerThemePaperBrown,
    'dark' => l10n.readerThemeDark,
    'night_blue' => l10n.readerThemeNightBlue,
    'violet' => l10n.readerThemeViolet,
    'black' => l10n.readerThemeBlack,
    'sky' => l10n.readerThemeSky,
    'mint' => l10n.readerThemeMint,
    'charcoal' => l10n.readerThemeCharcoal,
    'wine' => l10n.readerThemeWine,
    _ => l10n.readerThemeLight,
  };
}

const Color _emerald = Color(0xFF0E5A4F);
const Color _emeraldBright = Color(0xFF2FBF9B);
const Color _gold = Color(0xFFC08A2E);

/// فاتح.
const ReaderTheme readerThemeLight = ReaderTheme(
  id: 'light',
  bg: <Color>[Color(0xFFFCFBF7), Color(0xFFF4F6F3)],
  ink: Color(0xFF1C2420),
  accent: _emerald,
  glassDark: false,
);

/// كريمي.
const ReaderTheme readerThemeCream = ReaderTheme(
  id: 'cream',
  bg: <Color>[Color(0xFFF7EEDD), Color(0xFFF0E2C8)],
  ink: Color(0xFF3A2C1C),
  accent: Color(0xFF9C6D1C),
  glassDark: false,
);

/// رملي.
const ReaderTheme readerThemeSand = ReaderTheme(
  id: 'sand',
  bg: <Color>[Color(0xFFF3E6CF), Color(0xFFEAD9B8)],
  ink: Color(0xFF43331E),
  accent: Color(0xFFA67C2E),
  glassDark: false,
);

/// وردي هادئ.
const ReaderTheme readerThemeRose = ReaderTheme(
  id: 'rose',
  bg: <Color>[Color(0xFFF9ECEA), Color(0xFFF3DCD8)],
  ink: Color(0xFF4A2E2A),
  accent: Color(0xFFB06A5E),
  glassDark: false,
);

/// أخضر ناعم.
const ReaderTheme readerThemeGreen = ReaderTheme(
  id: 'green',
  bg: <Color>[Color(0xFFE7F0E4), Color(0xFFD8E8D5)],
  ink: Color(0xFF1E3325),
  accent: _emerald,
  glassDark: false,
);

/// زيتوني هادئ.
const ReaderTheme readerThemeOlive = ReaderTheme(
  id: 'olive',
  bg: <Color>[Color(0xFFF3F1E2), Color(0xFFE7E6CF)],
  ink: Color(0xFF2E3324),
  accent: Color(0xFF6B7A3A),
  glassDark: false,
);

/// بحري فاتح.
const ReaderTheme readerThemeSea = ReaderTheme(
  id: 'sea',
  bg: <Color>[Color(0xFFEAF4F4), Color(0xFFDAECEC)],
  ink: Color(0xFF1B3035),
  accent: Color(0xFF2A7F8A),
  glassDark: false,
);

/// بني ورقي.
const ReaderTheme readerThemePaperBrown = ReaderTheme(
  id: 'paper_brown',
  bg: <Color>[Color(0xFF2B211A), Color(0xFF1E1611)],
  ink: Color(0xFFF2E4CF),
  accent: Color(0xFFD9A45B),
  glassDark: true,
);

/// داكن.
const ReaderTheme readerThemeDark = ReaderTheme(
  id: 'dark',
  bg: <Color>[Color(0xFF0D1B17), Color(0xFF081210)],
  ink: Color(0xFFF0E8D8),
  accent: _emeraldBright,
  glassDark: true,
);

/// أزرق ليلي.
const ReaderTheme readerThemeNightBlue = ReaderTheme(
  id: 'night_blue',
  bg: <Color>[Color(0xFF0C1A2E), Color(0xFF071222)],
  ink: Color(0xFFEAF0FA),
  accent: Color(0xFF7FB2E5),
  glassDark: true,
);

/// أرجواني ليلي.
const ReaderTheme readerThemeViolet = ReaderTheme(
  id: 'violet',
  bg: <Color>[Color(0xFF1B1428), Color(0xFF120D1B)],
  ink: Color(0xFFF1E7FA),
  accent: Color(0xFFB79CFF),
  glassDark: true,
);

/// أسود نقي.
const ReaderTheme readerThemeBlack = ReaderTheme(
  id: 'black',
  bg: <Color>[Color(0xFF000000), Color(0xFF050505)],
  ink: Color(0xFFF5F0E6),
  accent: _gold,
  glassDark: true,
);

/// The sixteen themes in picker order (twelve approved 2026-12-26, plus
/// four more on 2026-12-27: sky, mint, charcoal, wine).
/// أزرق سماوي — airy cool sky.
const ReaderTheme readerThemeSky = ReaderTheme(
  id: 'sky',
  bg: <Color>[Color(0xFFEEF4FA), Color(0xFFE1ECF6)],
  ink: Color(0xFF1B2836),
  accent: Color(0xFF3A6F9B),
  glassDark: false,
);

/// نعناعي — fresh quiet mint.
const ReaderTheme readerThemeMint = ReaderTheme(
  id: 'mint',
  bg: <Color>[Color(0xFFEDF7F0), Color(0xFFDFF0E5)],
  ink: Color(0xFF173229),
  accent: Color(0xFF2C7A60),
  glassDark: false,
);

/// فحمي دافئ — warm charcoal for low-light reading.
const ReaderTheme readerThemeCharcoal = ReaderTheme(
  id: 'charcoal',
  bg: <Color>[Color(0xFF1B1A18), Color(0xFF11100F)],
  ink: Color(0xFFEDE7DC),
  accent: Color(0xFFC9A46A),
  glassDark: true,
);

/// عنابي — deep wine with a calm rose accent.
const ReaderTheme readerThemeWine = ReaderTheme(
  id: 'wine',
  bg: <Color>[Color(0xFF24161B), Color(0xFF150D10)],
  ink: Color(0xFFF3E8EA),
  accent: Color(0xFFD9A3AC),
  glassDark: true,
);

const List<ReaderTheme> kReaderThemes = <ReaderTheme>[
  readerThemeLight,
  readerThemeCream,
  readerThemeSand,
  readerThemeRose,
  readerThemeGreen,
  readerThemeOlive,
  readerThemeSea,
  readerThemePaperBrown,
  readerThemeDark,
  readerThemeNightBlue,
  readerThemeViolet,
  readerThemeBlack,
  readerThemeSky,
  readerThemeMint,
  readerThemeCharcoal,
  readerThemeWine,
];

/// The default reader theme for the app's current mode.
ReaderTheme readerThemeForBrightness(Brightness brightness) =>
    brightness == Brightness.dark ? readerThemeDark : readerThemeLight;

/// Resolves the persisted [id] against the app's [brightness].
///
/// An unknown or missing id keeps the old behaviour: the reader follows the
/// app's own light/dark mode until the member picks a theme.
ReaderTheme resolveReaderTheme(String? id, Brightness brightness) {
  for (final theme in kReaderThemes) {
    if (theme.id == id) return theme;
  }
  return readerThemeForBrightness(brightness);
}
