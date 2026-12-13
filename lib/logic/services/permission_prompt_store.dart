import 'package:shared_preferences/shared_preferences.dart';

/// Remembers which permission explanations the member has already been shown.
///
/// The two Android permissions the app needs — notifications, and the exact
/// alarms the wird reminder fires on — are asked for at the **start of the
/// first session**, each behind the app's own reason. The answers themselves
/// belong to the OS, so all this store keeps is "the explanation has been
/// shown": a member who answered «ليس الآن» is never nagged on every launch.
///
/// Install-scoped on purpose. They are device permissions, not account
/// preferences, so signing out does not bring the prompts back.
class PermissionPromptStore {
  /// Creates the store over the app's preferences.
  PermissionPromptStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _notificationsKey = 'prompt_notifications_shown';
  static const String _alarmsKey = 'prompt_alarms_shown';
  static const String _referralKey = 'prompt_referral_shown';

  /// Whether the notification explanation has already been shown.
  bool notificationsShown() => _preferences.getBool(_notificationsKey) ?? false;

  /// Records that the notification explanation was shown, whatever was chosen.
  Future<void> setNotificationsShown(bool shown) =>
      _preferences.setBool(_notificationsKey, shown);

  /// Whether the exact-alarm explanation has already been shown.
  bool alarmsShown() => _preferences.getBool(_alarmsKey) ?? false;

  /// Records that the exact-alarm explanation was shown.
  Future<void> setAlarmsShown(bool shown) =>
      _preferences.setBool(_alarmsKey, shown);

  /// Whether the «هل لديك كود دعوة؟» question has already been asked.
  ///
  /// Asked **after** the two permissions, once, and answered for good: «تخطي»
  /// is a real answer, so the member is never asked again — and a member who
  /// was invited can still enter a code from their Profile or the invitations
  /// board.
  bool referralShown() => _preferences.getBool(_referralKey) ?? false;

  /// Records that the invitation question was asked, whatever was chosen.
  Future<void> setReferralShown(bool shown) =>
      _preferences.setBool(_referralKey, shown);
}
