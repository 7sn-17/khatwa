import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/app_notification.dart';
import 'package:khatwa/data/repositories/notifications_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'notifications_provider.g.dart';

/// The notifications repository.
@Riverpod(keepAlive: true)
NotificationsRepository notificationsRepository(Ref ref) =>
    NotificationsRepository();

/// The member's inbox: their own notifications that were **really sent**,
/// newest first (Stage C).
///
/// Auto-dispose on purpose: the sheet is opened on demand, so every open reads
/// the truth again instead of showing a list that has been sitting in memory.
@riverpod
Future<List<AppNotification>> myNotifications(Ref ref) =>
    ref.watch(notificationsRepositoryProvider).fetchInbox();

/// The in-app announcements waiting for this member, oldest first.
///
/// One small read per app entry, by the announcement gate — never on a screen
/// change and never on a timer.
@riverpod
Future<List<PopupAnnouncement>> popupAnnouncements(Ref ref) =>
    ref.watch(notificationsRepositoryProvider).fetchPopupAnnouncements();

/// The bell badge: how many notifications the member has not read yet.
///
/// The server counts them (`my_unread_notifications`), so the number is the
/// real one even for notifications older than the page the inbox loads.
@riverpod
Future<int> unreadNotifications(Ref ref) =>
    ref.watch(notificationsRepositoryProvider).fetchUnreadCount();
