import 'package:material_ui/material_ui.dart';

/// Khatwa's visual world: a calm, warm "mushaf-like" reading surface on
/// Material 3.
///
/// The world lends only colour, type, shape and one signature move (the khatmah
/// progress rail); navigation, layout and controls stay standard Material, so
/// the app disappears into the daily reading task. Both schemes are
/// first-class — light for daytime, warm night for evening reading.
class AppTheme {
  AppTheme._();

  /// Deep palm green — the single accent for actions and state.
  static const Color _seed = Color(0xFF2E5E4E);

  /// Warm gold — the marker that shows where the group is in the khatmah.
  static const Color _goldLight = Color(0xFF8A6B23);
  static const Color _goldDark = Color(0xFFD8B25E);

  // Warm paper ground (day) and warm night ground (evening). Tinted neutrals,
  // never a neutral grey.
  static const Color _paperLowest = Color(0xFFFBF6EA);
  static const Color _paperLow = Color(0xFFF1E9D9);
  static const Color _paperSurface = Color(0xFFF6F0E4);
  static const Color _paperHigh = Color(0xFFE9DFC9);
  static const Color _paperHighest = Color(0xFFE1D5BB);
  static const Color _paperOutline = Color(0xFFD5C8AC);
  static const Color _ink = Color(0xFF221D14);

  static const Color _nightLowest = Color(0xFF100D08);
  static const Color _nightLow = Color(0xFF1E1912);
  static const Color _nightSurface = Color(0xFF16120C);
  static const Color _nightHigh = Color(0xFF2A2318);
  static const Color _nightHighest = Color(0xFF342C1F);
  static const Color _nightOutline = Color(0xFF4C4231);
  static const Color _nightInk = Color(0xFFEDE3CF);

  /// Container corner radius (Material 3; inside the 12–16 craft range).
  static const double radius = 16;

  /// The light theme (daytime reading).
  static ThemeData get light => _build(Brightness.light);

  /// The dark theme (evening reading).
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final scheme =
        ColorScheme.fromSeed(seedColor: _seed, brightness: brightness).copyWith(
          surface: isLight ? _paperSurface : _nightSurface,
          onSurface: isLight ? _ink : _nightInk,
          surfaceContainerLowest: isLight ? _paperLowest : _nightLowest,
          surfaceContainerLow: isLight ? _paperLow : _nightLow,
          surfaceContainerHigh: isLight ? _paperHigh : _nightHigh,
          surfaceContainerHighest: isLight ? _paperHighest : _nightHighest,
          outlineVariant: isLight ? _paperOutline : _nightOutline,
          tertiary: isLight ? _goldLight : _goldDark,
          onTertiary: isLight ? Colors.white : _nightSurface,
        );

    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
    );

    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        scrolledUnderElevation: 0,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: buttonShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: buttonShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(48, 44)),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        elevation: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );
  }
}
