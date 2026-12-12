import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The Android channel every pushed message lands in.
///
/// The sender names it (`android.notification.channel_id` in
/// `send-notifications`), so the two must agree. A high-importance channel is
/// what makes group news a heads-up notification rather than a silent line, and
/// the Arabic name is what the member reads in Android's settings — without it
/// the SDK shows its own generic "Miscellaneous" channel.
const AndroidNotificationChannel kActivityChannel = AndroidNotificationChannel(
  'khatwa_activity',
  'أخبار المجموعة',
  description: 'تشجيع، ومزايدات، وأخبار مجموعتك.',
  importance: Importance.high,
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
