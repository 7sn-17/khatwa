import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:khatwa/core/models/push_message.dart';

/// Firebase Cloud Messaging glue (PRD §12).
///
/// Minimal for now: the notification permission, the device registration id,
/// and the messages that arrive while the app is in the foreground. Registering
/// with the server and the four real messages arrive with the rest of
/// Phase 1.5.
class PushService {
  /// Asks for the notification permission (Android 13+). Returns whether it is
  /// granted. Never throws, so a device without Firebase is not fatal.
  Future<bool> requestPermission() async {
    try {
      final status = (await FirebaseMessaging.instance.requestPermission())
          .authorizationStatus;
      return status == AuthorizationStatus.authorized ||
          status == AuthorizationStatus.provisional;
    } on Object {
      return false;
    }
  }

  /// This device's registration id for FCM, or null when Firebase is off.
  ///
  /// Modern FCM registers an app instance by its Firebase Installation ID
  /// (FID), and the console's test-message field accepts it. The `onRegistered`
  /// event must be listened to before `register()` or it can be missed, and the
  /// manifest needs `firebase_messaging_installation_id_enabled` (see
  /// `tool/patch_android_release.py`).
  Future<String?> registrationId() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final registered = messaging.onRegistered.first.timeout(
        const Duration(seconds: 20),
        onTimeout: () => '',
      );
      await messaging.register();
      final id = await registered;
      return id.isEmpty ? null : id;
    } on Object {
      return null;
    }
  }

  /// Messages received while the app is open. The system does not show these,
  /// so the UI shows them itself.
  Stream<PushMessage> get foregroundMessages =>
      FirebaseMessaging.onMessage.map(toMessage);

  /// Maps a raw message to the plain model the UI uses.
  static PushMessage toMessage(RemoteMessage message) =>
      fromParts(notification: message.notification, data: message.data);

  /// Maps the parts of a message; split out so it can be tested without a
  /// platform channel.
  static PushMessage fromParts({
    RemoteNotification? notification,
    Map<String, dynamic> data = const <String, dynamic>{},
  }) => PushMessage(
    title: notification?.title ?? _string(data['title']),
    body: notification?.body ?? _string(data['body']),
  );

  static String? _string(Object? value) => value is String ? value : null;
}
