import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// Khatwa's visual world, built entirely from [KhatwaTokens].
///
/// One emerald family, warm gold for the khatmah markers, IBM Plex Sans Arabic
/// for every UI string. Navigation, layout and controls stay standard so the
/// app disappears into the daily reading task. Both schemes are first-class.
class AppTheme {
  AppTheme._();

  /// Backwards-compatible alias for the card radius. Prefer
  /// `KhatwaRadii.card`; older screens still read this.
  static const double radius = KhatwaRadii.card;

  /// The light theme (daytime).
  static ThemeData get light => _build(KhatwaTokens.light);

  /// The dark theme (evening reading).
  static ThemeData get dark => _build(KhatwaTokens.dark);

  static ThemeData _build(KhatwaTokens t) {
    final scheme = _scheme(t);
    final radius = BorderRadius.circular(KhatwaRadii.button);

    return ThemeData(
      useMaterial3: true,
      brightness: t.isDark ? Brightness.dark : Brightness.light,
      colorScheme: scheme,
      // Every string in the app is Arabic UI text.
      fontFamily: KhatwaText.family,
      scaffoldBackgroundColor: t.bg,
      canvasColor: t.bg,
      extensions: <ThemeExtension<dynamic>>[t],
      appBarTheme: AppBarTheme(
        backgroundColor: t.bg,
        foregroundColor: t.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontFamily: KhatwaText.family,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: t.ink,
        ),
        iconTheme: IconThemeData(color: t.ink, size: 22),
      ),
      dividerTheme: DividerThemeData(color: t.line, thickness: 1, space: 1),
      cardTheme: CardThemeData(
        color: t.card,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.card),
          side: BorderSide(color: t.line),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.card),
          side: BorderSide(color: t.line),
        ),
        // Plain sizes on purpose: the theme is built before ScreenUtilInit
        // exists (bootstrap error screens, tests).
        titleTextStyle: TextStyle(
          fontFamily: KhatwaText.family,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: t.ink,
        ),
        contentTextStyle: TextStyle(
          fontFamily: KhatwaText.family,
          fontSize: 13.5,
          color: t.muted,
          height: 1.6,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: t.card,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(KhatwaRadii.panel),
          ),
        ),
      ),
      // Flat emerald primary — no gradient, per the final prototype rules.
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
          backgroundColor: WidgetStatePropertyAll<Color>(t.pri),
          foregroundColor: WidgetStatePropertyAll<Color>(scheme.onPrimary),
          textStyle: const WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontFamily: KhatwaText.family,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(borderRadius: radius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(48, 48)),
          backgroundColor: WidgetStatePropertyAll<Color>(t.card),
          foregroundColor: WidgetStatePropertyAll<Color>(t.ink),
          side: WidgetStatePropertyAll<BorderSide>(BorderSide(color: t.line)),
          textStyle: const WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontFamily: KhatwaText.family,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          shape: WidgetStatePropertyAll<OutlinedBorder>(
            RoundedRectangleBorder(borderRadius: radius),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll<Size>(Size(44, 44)),
          foregroundColor: WidgetStatePropertyAll<Color>(t.pri),
          textStyle: const WidgetStatePropertyAll<TextStyle>(
            TextStyle(
              fontFamily: KhatwaText.family,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
      // The soft emerald chip group (privacy options, filters).
      chipTheme: ChipThemeData(
        backgroundColor: t.soft,
        selectedColor: t.pri,
        side: BorderSide.none,
        labelStyle: TextStyle(
          fontFamily: KhatwaText.family,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: t.pri,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: KhatwaText.family,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: scheme.onPrimary,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.chip),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return t.isDark ? const Color(0xFF6E847C) : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return t.pri;
          return t.line;
        }),
        trackOutlineColor: const WidgetStatePropertyAll<Color>(
          Colors.transparent,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: t.soft,
        hintStyle: TextStyle(
          fontFamily: KhatwaText.family,
          color: t.muted,
          fontSize: 13,
        ),
        labelStyle: TextStyle(
          fontFamily: KhatwaText.family,
          color: t.muted,
          fontSize: 13,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.button),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.button),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.button),
          borderSide: BorderSide(color: t.pri, width: 1.5),
        ),
      ),
      listTileTheme: ListTileThemeData(
        minVerticalPadding: 12,
        iconColor: t.pri,
        textColor: t.ink,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: t.ink,
        contentTextStyle: TextStyle(
          fontFamily: KhatwaText.family,
          color: t.bg,
          fontSize: 13,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(KhatwaRadii.button),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: t.pri,
        linearTrackColor: t.line,
      ),
      splashFactory: InkSparkle.splashFactory,
    );
  }

  /// Maps the token set onto a Material [ColorScheme].
  ///
  /// The bright dark-mode emerald takes the prototype's own dark ink
  /// (`#07332B`), which keeps white-on-green contrast honest in dark mode.
  static ColorScheme _scheme(KhatwaTokens t) {
    final onPrimary = t.isDark ? const Color(0xFF07332B) : Colors.white;
    const goldInk = Color(0xFF3D2C05);
    return ColorScheme(
      brightness: t.isDark ? Brightness.dark : Brightness.light,
      primary: t.pri,
      onPrimary: onPrimary,
      primaryContainer: t.card2,
      onPrimaryContainer: t.isDark ? t.ink : t.pri,
      secondary: t.gold,
      onSecondary: goldInk,
      secondaryContainer: t.goldSoft,
      onSecondaryContainer: t.goldText,
      tertiary: t.gold,
      onTertiary: t.isDark ? const Color(0xFF231A05) : goldInk,
      tertiaryContainer: t.goldSoft,
      onTertiaryContainer: t.goldText,
      error: t.danger,
      onError: Colors.white,
      errorContainer: t.sicRoseBg,
      onErrorContainer: t.sicRoseFg,
      surface: t.bg,
      onSurface: t.ink,
      onSurfaceVariant: t.muted,
      surfaceContainerLowest: t.isDark ? t.bg : t.card,
      surfaceContainerLow: t.card,
      surfaceContainer: t.card,
      surfaceContainerHigh: t.card2,
      surfaceContainerHighest: t.soft,
      outline: t.line,
      outlineVariant: t.line,
      shadow: t.shadow,
      scrim: const Color(0x99000000),
      inverseSurface: t.ink,
      onInverseSurface: t.bg,
      inversePrimary: t.gold2,
    );
  }
}
