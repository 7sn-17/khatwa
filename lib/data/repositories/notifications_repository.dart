import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/app_notification.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// The member's notification inbox (Stage C), through the RPCs that own it.
///
/// `notifications_log` is the outbox behind FCM. It already granted members a
/// `SELECT` on their own rows, but no update at all — which is why the screen
/// used to keep its read state in memory. Reading stays a named function anyway
/// (`my_notifications`) because the "how long ago" and the Damascus day have to
/// come from the server's clock, not the phone's.
class NotificationsRepository {
  /// How many notifications one sheet reads. The inbox is bounded on purpose:
  /// the server keeps two months of history, and nothing scrolls for ever.
  static const inboxLimit = 30;

  /// The member's own notifications that were really sent, newest first.
  Future<List<AppNotification>> fetchInbox({int limit = inboxLimit}) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_notifications',
      params: <String, Object?>{'p_limit': limit},
    );
    if (data is! List<dynamic>) return const <AppNotification>[];
    return <AppNotification>[
      for (final row in data)
        AppNotification.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The in-app announcements waiting for the signed-in member, oldest first
  /// (`my_popup_notifications`).
  ///
  /// Read once per app entry, never on navigation, and only rows that are still
  /// unseen — so each announcement pops exactly once.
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

  /// How many the member has not read yet — the bell badge.
  Future<int> fetchUnreadCount() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_unread_notifications',
    );
    return data is num ? data.toInt() : 0;
  }

  /// Marks the given notifications read, or **all** of them when [ids] is null.
  ///
  /// Returns how many were actually marked. It is idempotent server-side, so a
  /// retry after a dropped response cannot fail or double-count.
  Future<int> markRead({List<int>? ids}) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'mark_notifications_read',
      params: <String, Object?>{'p_ids': ids},
    );
    return data is num ? data.toInt() : 0;
  }
}
