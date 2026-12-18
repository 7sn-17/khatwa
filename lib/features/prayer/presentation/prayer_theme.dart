import 'package:khatwa/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The prayer feature uses the app's own theme.
///
/// The delivery shipped a cream/emerald palette of its own; the owner asked for
/// the production Khatwa identity everywhere (2026-12-18), so this file keeps
/// only the feature's helpers. The two `theme` functions remain as thin aliases
/// for tests and preview harnesses; they return the app's real themes, never a
/// second palette.
ThemeData prayerLightTheme() => AppTheme.light;

ThemeData prayerDarkTheme() => AppTheme.dark;

/// 12-hour Arabic time, e.g. 3:04 م.
String formatTimeAr(DateTime t) {
  final h24 = t.hour;
  final suffix = h24 < 12 ? 'ص' : 'م';
  var h = h24 % 12;
  if (h == 0) h = 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} $suffix';
}

String formatCountdown(Duration d) {
  final duration = d.isNegative ? Duration.zero : d;
  final h = duration.inHours;
  final m = duration.inMinutes % 60;
  final s = duration.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
