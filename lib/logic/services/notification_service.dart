import 'package:firebase_messaging/firebase_messaging.dart';

/// FCM setup. Token registration and topic/group subscriptions are wired in
/// Phase 1.5 (PRD §12). One notification per group, never per user.
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  Future<void> initialize() async {
    await FirebaseMessaging.instance.requestPermission();
  }

  Future<String?> getToken() => FirebaseMessaging.instance.getToken();
}
