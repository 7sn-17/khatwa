import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'avatar_cache.g.dart';

/// The last avatar URL shown for the signed-in user, kept across launches.
///
/// The profile loads over the network, so on a cold start the profile card
/// would fall back to the Google account photo and then swap to the uploaded
/// one — the visible flicker the owner reported on return. Remembering the
/// *effective* URL (uploaded photo first, Google photo otherwise) lets the
/// card draw the right picture immediately, before the profile has loaded.
///
/// The bytes themselves are not stored here: they are already kept for a year
/// by the image disk cache. This pins only *which* URL is chosen at launch.
/// The same pattern is meant to back every remote image (group images will use
/// it too), so one small string is persisted per resource.
@riverpod
class AvatarCache extends _$AvatarCache {
  /// Shared-preferences key holding the last shown avatar URL.
  static const String key = 'profile_avatar_url';

  @override
  String? build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final value = prefs.getString(key);
    return value == null || value.isEmpty ? null : value;
  }

  /// Persists [url] and applies it at once; a null or empty [url] clears the
  /// cache, so a removed photo stops showing.
  Future<void> set(String? url) async {
    final value = url == null || url.isEmpty ? null : url;
    state = value;
    final prefs = ref.read(sharedPreferencesProvider);
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, value);
    }
  }
}
