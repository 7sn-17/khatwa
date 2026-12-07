import 'package:material_ui/material_ui.dart';

/// Light and dark themes. The final visual design is a later phase owned by the
/// product owner (PRD §1.4) — keep this minimal and replaceable.
class AppTheme {
  AppTheme._();

  static ThemeData get light => _build(Brightness.light);

  static ThemeData get dark => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF946735),
      brightness: brightness,
    );
    return ThemeData(useMaterial3: true, colorScheme: scheme);
  }
}
