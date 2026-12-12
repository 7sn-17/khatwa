import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'effects_controller.g.dart';

/// Whether the app's overlay effects are drawn: today the toast's drop shadow
/// and its spring.
///
/// On by default. A user on a weak device can turn it off from Appearance →
/// «تقليل التأثيرات», and the toast then draws flat and enters with a plain
/// fade — no blurred shadow re-rasterised per frame.
///
/// The app draws **no** `BackdropFilter` anywhere: the toast's old sigma-5 blur
/// sat under an opaque card (invisible) and only cost a layer on every frame of
/// its entrance. This flag no longer gates a blur; it gates the shadow, and the
/// key keeps its old name so an existing preference survives.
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
