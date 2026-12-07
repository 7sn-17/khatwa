import 'package:firebase_messaging/firebase_messaging.dart';

/// FCM setup. Sending FIDs to Supabase and group subscriptions are wired in
/// Phase 1.5 (PRD §12). One notification per group, never per user.
class NotificationService {
  NotificationService._();

  /// The app-wide instance.
  static final NotificationService instance = NotificationService._();

  /// Requests notification permission and registers with FCM.
  Future<void> initialize() async {
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    await messaging.register();
  }

  /// Firebase Installation ID (FID) used as the direct-send target. This
  /// replaces the deprecated FCM token API in firebase_messaging 17.
  Stream<String> get onRegistered => FirebaseMessaging.instance.onRegistered;
}
