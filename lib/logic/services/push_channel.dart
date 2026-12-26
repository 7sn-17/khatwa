import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The Android channel every pushed message lands in.
///
/// The sender names it (`android.notification.channel_id` in
/// `send-notifications`), so the two must agree. The `_v2` identity is
/// deliberate: a channel's importance and sound are frozen when it is first
/// created, so an install that already owns an older/silent channel must get a
/// fresh channel whose defaults are max importance, sound and vibration. That
/// is what makes every push a heads-up pop-up, not just a status-bar line.
const AndroidNotificationChannel kActivityChannel = AndroidNotificationChannel(
  'khatwa_activity_v2',
  'أخبار المجموعة',
  description: 'تشجيع، ومزايدات، وأخبار مجموعتك.',
  importance: Importance.max,
);

/// Creates [kActivityChannel] on this device, once, before a message can
/// arrive.
///
/// Fail-soft: without it Android falls back to the SDK's own channel, so a
/// notification still arrives — it just would not carry the app's name or
/// importance.
Future<void> ensureActivityChannel() async {
  try {
    final android = FlutterLocalNotificationsPlugin()
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(kActivityChannel);
  } on Object {
    // Never fatal.
  }
}
