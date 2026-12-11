import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/notification_pref.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// Registers this device for notifications through the Phase 1.5 RPCs
/// (PRD §12).
///
/// The token is the Firebase Installation id; the server stores it against the
/// signed-in user and the Edge Function sends to it. Only the DATA layer talks
/// to Supabase.
class NotificationRepository {
  /// The member's five notification switches, each with its effective value.
  ///
  /// The server answers with all five whatever the member has stored, so a
  /// switch they never touched comes back on. A payload that is not a list is
  /// treated as a failure rather than as "no switches", because five toggles
  /// that lie are worse than one honest sentence.
  Future<List<NotificationPref>> fetchPrefs() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_notification_prefs',
    );
    if (data is! List) {
      throw const FormatException('unexpected_prefs_payload');
    }
    return <NotificationPref>[
      for (final row in data)
        NotificationPref.fromJson(
          (row as Map<Object?, Object?>).cast<String, Object?>(),
        ),
    ];
  }

  /// Turns one switch on or off. Returns the value the server stored.
  Future<bool> setPref(String kind, bool enabled) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'set_notification_pref',
      params: <String, Object?>{'p_kind': kind, 'p_enabled': enabled},
    );
    return data is bool ? data : enabled;
  }

  /// The in-app announcements waiting for the signed-in member, oldest first
  /// (`my_popup_notifications`).
  ///
  /// Read once per app entry, never on navigation, and only rows that are
  /// still unseen — so the popup shows each announcement exactly once.
  Future<List<PopupAnnouncement>> fetchPopupAnnouncements() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_popup_notifications',
    );
    if (data is! List<dynamic>) return const <PopupAnnouncement>[];
    return <PopupAnnouncement>[
      for (final row in data)
        PopupAnnouncement.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Marks one announcement seen, so it never reappears for this member.
  Future<void> markAnnouncementSeen(int id) async {
    await SupabaseService.client.rpc<Object?>(
      'mark_notifications_read',
      params: <String, Object?>{
        'p_ids': <int>[id],
      },
    );
  }

  /// Stores [token] as this device's registration for the caller.
  Future<void> registerDevice(String token) async {
    await SupabaseService.client.rpc<Object?>(
      'register_device',
      params: {'p_token': token, 'p_platform': 'android'},
    );
  }

  /// Removes [token] for the caller, so the account stops reaching this device.
  Future<void> unregisterDevice(String token) async {
    await SupabaseService.client.rpc<Object?>(
      'unregister_device',
      params: {'p_token': token},
    );
  }
}
