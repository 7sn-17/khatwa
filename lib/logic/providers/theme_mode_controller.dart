import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'theme_mode_controller.g.dart';

/// The user's day/night choice, persisted across launches.
///
/// The designed Profile screen has one switch with a sun (day) and a
/// moon/stars (night); the theme changes in the same frame the knob moves, so
/// this holds only the *preference* — the visual transition is the app's
/// `AnimatedTheme`/`ThemeData` swap.
///
/// `system` is the default: a fresh install follows the phone, and the first
/// tap on the switch pins an explicit choice.
@riverpod
class ThemeModeController extends _$ThemeModeController {
  /// Shared-preferences key holding `light` / `dark` / `system`.
  static const String key = 'theme_mode';

  @override
  ThemeMode build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return switch (prefs.getString(key)) {
      'dark' => ThemeMode.dark,
      'light' => ThemeMode.light,
      _ => ThemeMode.system,
    };
  }

  /// Persists [mode] and applies it immediately.
  Future<void> set(ThemeMode mode) async {
    state = mode;
    final value = switch (mode) {
      ThemeMode.dark => 'dark',
      ThemeMode.light => 'light',
      ThemeMode.system => 'system',
    };
    await ref.read(sharedPreferencesProvider).setString(key, value);
  }

  /// Flips day ↔ night, using [current] (the *effective* brightness) so a
  /// `system` preference still toggles the way the user expects.
  Future<void> toggle(Brightness current) =>
      set(current == Brightness.dark ? ThemeMode.light : ThemeMode.dark);
}
