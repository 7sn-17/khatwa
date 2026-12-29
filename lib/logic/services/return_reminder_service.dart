import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/logic/services/app_notification_bus.dart';
import 'package:khatwa/logic/services/return_reminder_plan.dart';
import 'package:timezone/timezone.dart' as tz;

/// Schedules the device-local «تذكير بالعودة» series.
///
/// A member who has not opened the app for two days gets a friendly reminder
/// at 6:00 PM device time; every later one follows three days later, forever,
/// cycling the three fixed messages. A batch of thirty is armed at once on
/// every app open (because an app that is not opened cannot schedule the next
/// one), so each open cancels the previous ids, resets the rotation to the
/// first text and arms a fresh series. Nothing here prompts for permissions;
/// a member who refused notifications simply does not receive them, like every
/// other app notification. Fail-soft throughout.
class ReturnReminderService {
  /// Creates the service; [plugin] and [clock] are injectable for tests.
  ReturnReminderService({
    FlutterLocalNotificationsPlugin? plugin,
    DateTime Function()? clock,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _clock = clock ?? DateTime.now;

  final FlutterLocalNotificationsPlugin _plugin;
  final DateTime Function() _clock;

  /// The channel's stable identity. It is created at runtime and only appears
  /// in Android's system notification settings, never in app settings.
  static const String channelId = 'return_reminders_v1';

  /// The channel name shown in the system's notification settings.
  static const String channelName = 'تذكير بالعودة';

  /// The channel description shown in the system's notification settings.
  static const String channelDescription = 'تذكير بالعودة إلى التطبيق.';

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      channelId,
      channelName,
      channelDescription: channelDescription,
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
    ),
  );

  bool _ready = false;
  bool _handlerRegistered = false;

  /// Called when the member taps a return reminder; the gate routes it home.
  void Function()? onReturnTapped;

  /// Prepares the shared plugin bus and creates the channel. Safe to call
  /// repeatedly; never throws and never asks for a permission.
  Future<void> init() async {
    if (_ready) return;
    try {
      if (!_handlerRegistered) {
        AppNotificationBus.addHandler((response) {
          if (!isReturnPayload(response.payload)) return;
          onReturnTapped?.call();
        });
        _handlerRegistered = true;
      }
      await AppNotificationBus.ensureInitialized(_plugin);
      await _createChannel();
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          isReturnPayload(payload)) {
        onReturnTapped?.call();
      }
    } on Object {
      _ready = false;
    }
  }

  /// Cancels the previous batch and arms a fresh series from the current
  /// clock.
  ///
  /// Every open restarts the rotation at the first text and the first reminder
  /// is two days later at 6:00 PM device time. Never throws.
  Future<void> resetAndSchedule() async {
    await init();
    try {
      await _cancelScheduled();
      final exact = await _exactAllowed();
      final now = _clock();
      final occurrences = planReturnReminders(now: now);
      for (final occurrence in occurrences) {
        await _plugin.zonedSchedule(
          id: occurrence.id,
          title: occurrence.title,
          body: occurrence.body,
          scheduledDate: tz.TZDateTime.from(occurrence.at, tz.UTC),
          notificationDetails: _details,
          payload: '$returnPayloadPrefix${occurrence.index}',
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
    } on Object {
      // Fail-soft: a local reminder never blocks the app.
    }
  }

  /// Cancels every scheduled return reminder by its own reserved ids.
  Future<void> cancelAll() async {
    await init();
    try {
      await _cancelScheduled();
    } on Object {
      // Fail-soft.
    }
  }

  Future<void> _cancelScheduled() async {
    for (var index = 0; index < kReturnReminderCount; index++) {
      await _plugin.cancel(id: returnReminderId(index));
    }
  }

  Future<bool> _exactAllowed() async {
    try {
      return await _android?.canScheduleExactNotifications() ?? false;
    } on Object {
      return false;
    }
  }

  Future<void> _createChannel() async {
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.max,
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
}
