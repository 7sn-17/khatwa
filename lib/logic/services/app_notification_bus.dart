import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// One `flutter_local_notifications` plugin, one method-channel handler.
///
/// Several features schedule notifications (the wird reminders and the prayer
/// feature). The plugin keeps a single response callback, so initialising it
/// twice silently replaces the first caller's tap handling. This bus makes the
/// first initialisation the only one, and fans every response out to all
/// registered handlers, which filter their own payloads.
class AppNotificationBus {
  AppNotificationBus._();

  static const AndroidInitializationSettings _android =
      AndroidInitializationSettings('ic_notification');

  static final List<void Function(NotificationResponse)> _handlers =
      <void Function(NotificationResponse)>[];

  static bool _initialized = false;

  /// Registers a tap handler. Call before [ensureInitialized].
  static void addHandler(void Function(NotificationResponse) handler) {
    _handlers.add(handler);
  }

  /// Initialises the plugin once, or does nothing when already initialised.
  ///
  /// Fail-soft: a device where the plugin cannot initialise simply gets no
  /// notifications, and the calling feature remains usable.
  static Future<bool> ensureInitialized(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    if (_initialized) return true;
    try {
      final ok = await plugin.initialize(
        settings: const InitializationSettings(android: _android),
        onDidReceiveNotificationResponse: (response) {
          for (final handler in List<void Function(NotificationResponse)>.of(
            _handlers,
          )) {
            try {
              handler(response);
            } on Object {
              // One handler's failure must not swallow the others.
            }
          }
        },
      );
      return _initialized = ok ?? false;
    } on Object {
      _initialized = false;
      return false;
    }
  }
}

/// The prefix that marks a payload as the prayer feature's (the reminders use
/// the bare group id, so they must be able to tell the two apart).
const String prayerPayloadPrefix = 'prayer:';

bool isPrayerPayload(String? payload) =>
    payload != null && payload.startsWith(prayerPayloadPrefix);

/// The prefix that marks a payload as an adhkar reminder's. The category key
/// follows the colon (`morning`, `evening`, `sleep`).
const String adhkarPayloadPrefix = 'adhkar:';

bool isAdhkarPayload(String? payload) =>
    payload != null && payload.startsWith(adhkarPayloadPrefix);

/// The prefix that marks a payload as the «تذكير بالعودة» series'. The batch
/// slot follows the colon; the payload is never a group id.
const String returnPayloadPrefix = 'return:';

bool isReturnPayload(String? payload) =>
    payload != null && payload.startsWith(returnPayloadPrefix);
