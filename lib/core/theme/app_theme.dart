import 'package:material_ui/material_ui.dart';

/// Light and dark themes. The final visual design is a later phase (PRD §1.4).
class AppTheme {
  AppTheme._();

  /// The light theme.
  static ThemeData get light => _build(Brightness.light);

  /// The dark theme.
  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF946735),
      brightness: brightness,
    );
    return ThemeData(colorScheme: scheme);
  }
}
