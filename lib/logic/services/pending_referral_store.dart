import 'package:shared_preferences/shared_preferences.dart';

/// The invitation code a member entered **while offline**, waiting for a
/// connection.
///
/// One code, because a member is referred once: a second entry is either a
/// correction of the first (the newest code is the one they mean) or a refusal
/// the server will state anyway. Keeping the newest is therefore both simpler
/// and more honest than a queue.
///
/// Install-scoped, like the other device stores, and never cleared on a
/// sign-out — the code belongs to the account that typed it, and the next
/// successful entry (from any of that account's sessions) takes it.
class PendingReferralStore {
  /// Creates the store over the app's preferences.
  PendingReferralStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _key = 'pending_referral_code_v1';

  /// The code still waiting, or null when there is none.
  String? read() => _preferences.getString(_key);

  /// Replaces (or clears) the waiting code.
  Future<void> write(String? code) => code == null || code.isEmpty
      ? _preferences.remove(_key)
      : _preferences.setString(_key, code.toUpperCase());
}
