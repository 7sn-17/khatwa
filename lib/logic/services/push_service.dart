import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:khatwa/core/models/push_message.dart';

/// Firebase Cloud Messaging glue (PRD §12).
///
/// It owns the notification permission, the device registration id, the
/// messages that arrive while the app is open, and the notification the user
/// taps. Registering the id with the server and reacting to the messages lives
/// in the logic layer, so this stays a thin, testable wrapper.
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
  /// (FID), and the server stores that id to address the device. The
  /// `onRegistered` event must be listened to before `register()` or it can be
  /// missed, and the manifest needs
  /// `firebase_messaging_installation_id_enabled` (see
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

  /// Messages the user tapped while the app was in the background.
  Stream<PushMessage> get openedMessages =>
      FirebaseMessaging.onMessageOpenedApp.map(toMessage);

  /// The message that launched the app from a terminated state, if any, so a
  /// tap still opens the right screen on a cold start.
  Future<PushMessage?> initialMessage() async {
    try {
      final message = await FirebaseMessaging.instance.getInitialMessage();
      return message == null ? null : toMessage(message);
    } on Object {
      return null;
    }
  }

  /// Maps a raw message to the plain model the app uses.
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
    data: _stringMap(data),
  );

  static String? _string(Object? value) => value is String ? value : null;

  static Map<String, String> _stringMap(Map<String, dynamic> data) => {
    for (final entry in data.entries) entry.key: '${entry.value}',
  };
}
