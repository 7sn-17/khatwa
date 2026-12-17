import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Khatwa design tokens, taken from the approved prototype
/// (uploaded reference: IBM Plex Sans Arabic, emerald + gold).
///
/// Two coordinated green identities, one system (owner, 2026-12-17):
///
/// * **Morning** (light) — a natural sage family built on `#63845F`: a soft
///   green-tinted ground, near-white cards, sage chips and hairlines.
/// * **Evening** (dark) — a deep green family built on `#123D32`: the raised
///   surface, a deeper ground, lighter chips and hairlines, and a bright mint
///   for actions so everything on it stays readable.
///
/// Gold is the one warm family in both, and it is never replaced by green; the
/// two modes never share a primary green. Do not add new brand colours: every
/// surface comes from here or from `KhatwaTokens` (which these mirror — see
/// `design_tokens.dart`).
class KhatwaColors {
  KhatwaColors._();

  /// The Morning identity's primary green.
  static const Color emerald = Color(0xFF63845F);
  static const Color hero = Color(0xFF0E4F45);
  static const Color heroDeep = Color(0xFF0A3A33);
  static const Color gold = Color(0xFFC08A2E);
  static const Color goldSoft = Color(0xFFF6E9CC);
  static const Color goldText = Color(0xFF7A5412);
  static const Color goldTextDark = Color(0xFFF0CF86);
  static const Color goldSoftDark = Color(0xFF3A2E12);
  static const Color lightBackground = Color(0xFFF1F6EC);
  static const Color lightCard = Colors.white;
  static const Color darkBackground = Color(0xFF0B2A22);
  static const Color darkCard = Color(0xFF123D32);
  static const Color darkSurface = Color(0xFF184A3C);
  static const Color lightMuted = Color(0xFF66766F);
  static const Color darkMuted = Color(0xFF93A8A0);
  static const Color lightInk = Color(0xFF12211F);
  static const Color darkInk = Color(0xFFE7F0EC);
  static const Color lightLine = Color(0xFFD9E6CE);
  static const Color darkLine = Color(0xFF20513F);
  static const Color lightSoft = Color(0xFFE5EFDC);
  static const Color darkSoft = Color(0xFF184A3C);

  /// A surface strip — a bar or a footer behind white type — in each identity.
  ///
  /// The Adhkar cards' footer uses this: the morning sage in light, the evening
  /// deep green in dark. Both carry white type (4.2:1 and 12:1) and the gold
  /// disc unchanged, and neither is the warm scrim that read as brown over a
  /// photograph.
  static const Color stripLight = emerald;
  static const Color stripDark = darkCard;

  /// Emerald in dark mode (HTML dark --pri).
  static const Color emeraldDark = Color(0xFF4CC5A5);

  /// Freeze: dot blue and the count-badge deep blue.
  static const Color freezeBlue = Color(0xFF4A90C2);
  static const Color freezeDeep = Color(0xFF0369A1);
  static const Color danger = Color(0xFFC4443B);

  /// The soft ground a danger control sits on, and its dark twin: a red that
  /// reads as a warning without shouting, in both themes.
  static const Color dangerSoft = Color(0xFFF8E4E1);
  static const Color dangerSoftDark = Color(0xFF3B2320);

  /// The heart that flies out of an encouragement («شجّعه»): a warm rose, a
  /// little brighter than [danger] so it reads as affection rather than an
  /// error, with a lighter twin for dark surfaces.
  static const Color heart = Color(0xFFD2544C);
  static const Color heartDark = Color(0xFFF0938C);
  static const Color info = Color(0xFF2E7CC0);
  static const Color warning = Color(0xFFE08A00);
  static const Color success = Color(0xFF1E8E5A);

  /// Bright success green for dark mode (HTML dark accent
  /// `#4ade9e`): success *text and icons* on a dark surface must
  /// use this, never `#1E8E5A`, which is nearly invisible on
  /// `#123D32` / `#184A3C`. Filled success dots keep `success`.
  static const Color successBright = Color(0xFF4ADE9E);
}

/// Theme mode controller.
///
/// The sun/moon switch on the Settings screen toggles this notifier.
/// The theme changes instantly in the same moment the knob slides:
/// no fill/circle-expand animation, no segmented day/night control.
///
/// When applying this package, wire this notifier to the repo's own
/// theme provider if one exists; otherwise use it as-is from main().
class ThemeModeNotifier extends ValueNotifier<ThemeMode> {
  ThemeModeNotifier() : super(ThemeMode.light);

  /// Called with the mode just chosen, so the app can persist it.
  ///
  /// `KhatwaApp` assigns this once and writes the choice through
  /// `ThemeModeController`; a notifier built by a test leaves it null and
  /// never touches storage.
  void Function(ThemeMode mode)? onChanged;

  bool get isDark => value == ThemeMode.dark;

  void toggle() => setDark(!isDark);

  void setDark(bool dark) {
    final mode = dark ? ThemeMode.dark : ThemeMode.light;
    if (value == mode) return;
    value = mode;
    onChanged?.call(mode);
  }
}

/// The one theme notifier the whole app shares.
///
/// `lib/app.dart` builds `MaterialApp.themeMode` from it, and both the
/// Settings day/night switch and the reader's ⋮ menu move it — so the two
/// can never disagree. `KhatwaApp` assigns [ThemeModeNotifier.onChanged] to
/// persist the choice through `themeModeControllerProvider`; it lives here
/// (next to the class) so the reader can reach it without importing the
/// router.
final ThemeModeNotifier khatwaThemeNotifier = ThemeModeNotifier();

class AppTheme {
  AppTheme._();

  static const String fontFamily = 'IBM Plex Sans Arabic';

  static ThemeData get lightTheme => _build(
    brightness: Brightness.light,
    background: KhatwaColors.lightBackground,
    card: KhatwaColors.lightCard,
    onCard: KhatwaColors.lightInk,
    muted: KhatwaColors.lightMuted,
  );

  static ThemeData get darkTheme => _build(
    brightness: Brightness.dark,
    background: KhatwaColors.darkBackground,
    card: KhatwaColors.darkCard,
    onCard: KhatwaColors.darkInk,
    muted: KhatwaColors.darkMuted,
  );

  /// Aliases matching the repo's previous API (`AppTheme.light` /
  /// `AppTheme.dark`, used by `lib/app.dart`).
  static ThemeData get light => lightTheme;

  static ThemeData get dark => darkTheme;

  static ThemeData _build({
    required Brightness brightness,
    required Color background,
    required Color card,
    required Color onCard,
    required Color muted,
  }) {
    // Every Material-level colour comes from the same tokens the screens read,
    // for THIS brightness — so the two identities reach the framework widgets
    // (switch, ripple, seed scheme) instead of only the app's own surfaces.
    final tokens = brightness == Brightness.dark
        ? KhatwaTokens.dark
        : KhatwaTokens.light;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: tokens.pri,
      brightness: brightness,
      primary: tokens.pri,
      secondary: tokens.gold,
      surface: card,
    );
    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      // Press feedback is the app's own scale animation; the ink is only a
      // quiet tint. Material 3's Android default is `InkSparkle`, which draws
      // the press with a **fragment shader** — on some GPUs/drivers that shader
      // fails and the splash is composited as a black rectangle around the
      // pressed control (the "black squares" users reported on the bottom bar
      // and inside screens, on some devices only). `InkRipple` is the same
      // Material ink drawn with vectors, so the press still ripples, and the
      // shader leaves the press path entirely: it is the only device-dependent
      // drawing that happens *because* something was pressed.
      splashFactory: InkRipple.splashFactory,
      splashColor: tokens.pri.withValues(alpha: 0.10),
      highlightColor: tokens.pri.withValues(alpha: 0.06),
      scaffoldBackgroundColor: background,
      fontFamily: fontFamily,
      // The design tokens as a ThemeExtension. This is what makes
      // `KhatwaTokens.of(context)` return THIS theme's tokens (it used to fall
      // back to `light` even in dark mode) and — because Flutter lerps theme
      // extensions — it lets token-driven colours animate on a day/night
      // switch instead of snapping.
      extensions: <ThemeExtension<dynamic>>[
        if (brightness == Brightness.dark)
          KhatwaTokens.dark
        else
          KhatwaTokens.light,
      ],
      appBarTheme: AppBarTheme(
        backgroundColor: background,
        foregroundColor: onCard,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: onCard,
        ),
      ),
      cardTheme: CardThemeData(
        color: card,
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      // Calm motion everywhere: no pop/bounce, no flash on tab switch.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        },
      ),
      textTheme: TextTheme(
        titleLarge: TextStyle(
          fontFamily: fontFamily,
          fontSize: 20,
          fontWeight: FontWeight.w700,
          color: onCard,
        ),
        titleMedium: TextStyle(
          fontFamily: fontFamily,
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: onCard,
        ),
        bodyLarge: TextStyle(
          fontFamily: fontFamily,
          fontSize: 15,
          color: onCard,
        ),
        bodyMedium: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          color: onCard,
        ),
        bodySmall: TextStyle(
          fontFamily: fontFamily,
          fontSize: 12,
          color: muted,
        ),
        labelLarge: TextStyle(
          fontFamily: fontFamily,
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: onCard,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: KhatwaColors.gold,
          foregroundColor: Colors.white,
          minimumSize: const Size.fromHeight(52),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: fontFamily,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? KhatwaColors.gold
              : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? tokens.pri
              : tokens.muted.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
