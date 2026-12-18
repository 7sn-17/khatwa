import 'package:material_ui/material_ui.dart';

/// Khatwa emerald identity for the prayer feature.
/// Dark: deep emerald-charcoal, warm cream text, muted gold accents.
class PrayerColors {
  PrayerColors._();
  static const emerald = Color(0xFF0E6B57);
  static const emeraldDeep = Color(0xFF0A453C);
  static const emeraldBright = Color(0xFF12836A);
  static const gold = Color(0xFFC9A24B);
  static const goldMuted = Color(0xFFB08D3E);
  static const cream = Color(0xFFF7F2E7);
  static const paperLight = Color(0xFFFAF7F0);
  static const inkLight = Color(0xFF1C2A26);
  static const bgDark = Color(0xFF0B1F1B);
  static const cardDark = Color(0xFF14302A);
  static const cardDarkAlt = Color(0xFF1A3A32);
  static const inkDark = Color(0xFFF2EBD9);
}

ThemeData prayerLightTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: PrayerColors.emerald,
        brightness: Brightness.light,
      ).copyWith(
        primary: PrayerColors.emerald,
        secondary: PrayerColors.goldMuted,
        surface: Colors.white,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: PrayerColors.paperLight,
    cardColor: Colors.white,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: PrayerColors.inkLight,
    ),
  );
}

ThemeData prayerDarkTheme() {
  final scheme =
      ColorScheme.fromSeed(
        seedColor: PrayerColors.emerald,
        brightness: Brightness.dark,
      ).copyWith(
        primary: const Color(0xFF3FA98C),
        secondary: PrayerColors.gold,
        surface: PrayerColors.cardDark,
        onSurface: PrayerColors.inkDark,
      );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: PrayerColors.bgDark,
    cardColor: PrayerColors.cardDark,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      elevation: 0,
      foregroundColor: PrayerColors.inkDark,
    ),
  );
}

/// 12-hour Arabic time, e.g. 3:04 م.
String formatTimeAr(DateTime t) {
  final h24 = t.hour;
  final suffix = h24 < 12 ? 'ص' : 'م';
  var h = h24 % 12;
  if (h == 0) h = 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} $suffix';
}

String formatCountdown(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
