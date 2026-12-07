import 'package:shared_preferences/shared_preferences.dart';

/// The notification registration id this device last registered (PRD §12).
///
/// Kept locally so signing out can forget the device without waiting for
/// Firebase to hand the id over again.
class DeviceTokenStore {
  /// Creates a store over the app's preferences.
  DeviceTokenStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _key = 'registered_device_token';

  /// The id registered the last time this device was signed in.
  String? read() => _preferences.getString(_key);

  /// Remembers a new registration id.
  Future<void> write(String token) => _preferences.setString(_key, token);

  /// Forgets it.
  Future<void> clear() => _preferences.remove(_key);
}
