import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:khatwa/core/models/push_message.dart';

/// Firebase Cloud Messaging glue (PRD §12).
///
/// It owns the notification permission, the device registration id, the
/// messages that arrive while the app is open, and the notification the user
/// taps. Registering the id with the server and reacting to the messages lives
/// in the logic layer, so this stays a thin, testable wrapper.
///
/// The permission and the registration are **coalesced**: a call made while one
/// is already in flight returns the same future, so the plugin never sees two
/// requests at once (it logs "a request for permissions is already running"),
/// and an already-granted device is not asked again.
class PushService {
  // Static, so every `PushService()` in the app shares one in-flight request.
  static Future<bool>? _permissionRequest;
  static Future<String?>? _registration;

  /// Asks for the notification permission (Android 13+). Returns whether it is
  /// granted. Never throws, so a device without Firebase is not fatal.
  ///
  /// Concurrent callers (startup, the profile card) share one request, and a
  /// device that is already granted is not asked again.
  Future<bool> requestPermission() => _permissionRequest ??=
      _requestPermission().whenComplete(() => _permissionRequest = null);

  Future<bool> _requestPermission() async {
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.getNotificationSettings();
      if (_isGranted(settings.authorizationStatus)) return true;
      final status = (await messaging.requestPermission()).authorizationStatus;
      return _isGranted(status);
    } on Object {
      return false;
    }
  }

  /// Whether notifications are allowed right now, **without prompting**.
  ///
  /// The first-run explanation asks this before its own dialog, so a device
  /// that already granted the permission (a restore, a re-install over the
  /// same grant) never sees a question whose answer it already knows.
  Future<bool> notificationsAllowed() async {
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      return _isGranted(settings.authorizationStatus);
    } on Object {
      return false;
    }
  }

  /// Fires with this app instance's FID whenever FCM registers it: on the
  /// routine sync at startup, on a rotation, and on every manual `register()`.
  ///
  /// It is a **broadcast** value, so an emission nobody is listening to is
  /// gone; whoever needs the FID must subscribe for as long as it matters
  /// rather than await one event (FCM's own guidance is to upload the FID each
  /// time this fires, even when it is unchanged — the server may have lost the
  /// row, and a locally cached id that is never re-sent leaves the account
  /// permanently unreachable).
  Stream<String> get registeredIds => FirebaseMessaging.instance.onRegistered;

  /// This device's FID, registering the app instance first, or null when
  /// Firebase is off.
  ///
  /// Modern FCM addresses an app instance by its Firebase Installation ID
  /// (FID) — the deprecated `getToken()` is not used anywhere — and
  /// `register()` never returns it: the id only arrives through
  /// [registeredIds]. An instance that is **already** registered emits nothing
  /// new, which is why waiting for a single event quietly failed forever on
  /// every launch after the first. The fallback is a forced re-registration
  /// (`unregister` + `register`), which reuses the same FID.
  ///
  /// The `onRegistered` event must be listened to before `register()` or it can
  /// be missed, and the manifest needs
  /// `firebase_messaging_installation_id_enabled` (see
  /// `tool/patch_android_release.py`). Concurrent callers share one attempt.
  Future<String?> registrationId() => _registration ??= _registrationId()
      .whenComplete(() => _registration = null);

  Future<String?> _registrationId() async {
    try {
      final messaging = FirebaseMessaging.instance;
      for (var attempt = 0; attempt < 2; attempt++) {
        // Subscribe before asking, so the answer cannot land first.
        final registered = messaging.onRegistered.first.timeout(
          const Duration(seconds: 15),
          onTimeout: () => '',
        );
        await messaging.register();
        final id = await registered;
        if (id.isNotEmpty) return id;

        // Already registered: a no-op emits nothing, so force one. The FID is
        // reused, so a device that was receiving pushes keeps receiving them.
        try {
          await messaging.unregister();
        } on Object {
          // Nothing to undo — the second attempt reports the real failure.
        }
      }
      return null;
    } on Object {
      return null;
    }
  }

  /// Records a registration failure where it can actually be seen.
  ///
  /// A device that cannot register is invisible from the server (no FID, so no
  /// push), and the app used to swallow the reason. Crashlytics keeps it.
  Future<void> reportFailure(Object error, StackTrace stack) async {
    try {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: 'notification registration (FID)',
      );
    } on Object {
      // Diagnostics must never become a failure of their own.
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

  static bool _isGranted(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  static String? _string(Object? value) => value is String ? value : null;

  static Map<String, String> _stringMap(Map<String, dynamic> data) => {
    for (final entry in data.entries) entry.key: '${entry.value}',
  };
}
