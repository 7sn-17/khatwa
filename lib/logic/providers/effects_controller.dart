import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'effects_controller.g.dart';

/// Whether the soft backdrop blur is drawn behind sheets, dialogs and the
/// toast.
///
/// On by default (a light, reduced blur), because the design uses it to lift
/// the overlay off the page. A user on a weak device can turn it off from
/// Appearance, which removes every `BackdropFilter` — and the per-frame
/// `saveLayer` that comes with it — from the app.
@riverpod
class BlurEffects extends _$BlurEffects {
  /// Shared-preferences key holding the blur preference.
  static const String key = 'blur_effects';

  @override
  bool build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return prefs.getBool(key) ?? true;
  }

  /// Persists [enabled] and applies it immediately.
  Future<void> set(bool enabled) async {
    state = enabled;
    await ref.read(sharedPreferencesProvider).setBool(key, enabled);
  }
}
