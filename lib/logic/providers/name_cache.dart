import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'name_cache.g.dart';

/// The last display name shown for the signed-in user, kept across launches.
///
/// The profile loads over the network, so on a cold start the card would draw
/// the Google account's name first and then swap to the name the member
/// actually saved — the visible flicker the owner reported. Remembering the
/// last shown name lets the first frame be right, exactly like [AvatarCache]
/// does for the photo.
///
/// Only a small string is stored; it is not a second source of truth. The
/// profile read still wins the moment it lands, and a rename writes through
/// this cache so the next launch cannot show the old name either.
@riverpod
class NameCache extends _$NameCache {
  /// Shared-preferences key holding the last shown display name.
  static const String key = 'profile_display_name';

  @override
  String? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final value = prefs.getString(key);
    return value == null || value.isEmpty ? null : value;
  }

  /// Persists [name] and applies it at once; a null or empty [name] clears the
  /// cache, so a cleared profile stops showing a stale one.
  Future<void> set(String? name) async {
    final value = name == null || name.trim().isEmpty ? null : name.trim();
    state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }
}
