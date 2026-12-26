import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/logic/services/adhkar_reminder_plan.dart';
import 'package:khatwa/logic/services/app_notification_bus.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// Schedules the device's three daily adhkar reminders (morning, evening,
/// sleep) behind one persisted switch.
///
/// Local only and fail-soft, like the wird reminder service: every schedule
/// one-shot in Damascus wall-clock time, so an offline launch still knows what
/// to arm and no server job or notification type is involved.
class AdhkarReminderService {
  /// Creates the service over the app's reminder store.
  AdhkarReminderService(this._store, {FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final ReminderPrefsStore _store;
  final FlutterLocalNotificationsPlugin _plugin;

  static const String channelId = 'adhkar_reminders_v1';
  static const String channelName = 'تذكير الأذكار';
  static const String channelDescription =
      'تنبيه يومي بأذكار الصباح والمساء والنوم.';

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

  /// Called when a member taps an adhkar reminder, with the category key
  /// (`morning`, `evening`, `sleep`). The provider hands this to the shell.
  void Function(String categoryKey)? onAdhkarTapped;

  /// Prepares timezones, the shared plugin bus and the high-importance
  /// channel. Safe to call repeatedly; never throws.
  Future<void> init() async {
    if (_ready) return;
    try {
      tz.initializeTimeZones();
      if (!_handlerRegistered) {
        AppNotificationBus.addHandler((response) {
          final payload = response.payload;
          if (!isAdhkarPayload(payload)) return;
          _handleTap(payload!);
        });
        _handlerRegistered = true;
      }
      await AppNotificationBus.ensureInitialized(_plugin);
      await _createChannel();
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          isAdhkarPayload(payload)) {
        _handleTap(payload!);
      }
    } on Object {
      _ready = false;
    }
  }

  /// Arms all three reminders when the switch is on, cancels them when off.
  Future<void> sync() async {
    await init();
    try {
      if (!_store.isAdhkarReminderEnabled()) {
        await _cancelAll();
        return;
      }
      final exact = await _android?.canScheduleExactNotifications() ?? true;
      final now = _now();
      final planned = planAdhkarReminders(now: now);
      final plannedIds = <int>{};
      for (final occurrence in planned) {
        final id = adhkarReminderId(occurrence.slot, occurrence.day);
        plannedIds.add(id);
        await _plugin.zonedSchedule(
          id: id,
          title: occurrence.slot.title,
          body: occurrence.slot.body,
          scheduledDate: occurrence.at,
          notificationDetails: _details,
          payload: '$adhkarPayloadPrefix${occurrence.slot.key}',
          androidScheduleMode: exact
              ? AndroidScheduleMode.exactAllowWhileIdle
              : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      for (final day in _managedDays(now)) {
        for (final slot in AdhkarReminderSlot.values) {
          final id = adhkarReminderId(slot, day);
          if (!plannedIds.contains(id)) await _plugin.cancel(id: id);
        }
      }
    } on Object {
      // Fail-soft: a local reminder never blocks the app.
    }
  }

  /// Cancels every adhkar reminder this service owns.
  Future<void> cancelAll() async {
    await init();
    try {
      await _cancelAll();
    } on Object {
      // Fail-soft.
    }
  }

  Future<void> _cancelAll() async {
    final now = _now();
    for (final day in _managedDays(now)) {
      for (final slot in AdhkarReminderSlot.values) {
        await _plugin.cancel(id: adhkarReminderId(slot, day));
      }
    }
  }

  Iterable<String> _managedDays(tz.TZDateTime now) sync* {
    for (var offset = -1; offset <= kAdhkarReminderPlanDays; offset++) {
      yield _dayKeyFor(now, offset);
    }
  }

  String _dayKeyFor(tz.TZDateTime now, int offset) {
    final shifted = tz.TZDateTime(
      now.location,
      now.year,
      now.month,
      now.day + offset,
    );
    return '${shifted.year.toString().padLeft(4, '0')}-'
        '${shifted.month.toString().padLeft(2, '0')}-'
        '${shifted.day.toString().padLeft(2, '0')}';
  }

  void _handleTap(String payload) {
    final key = payload.substring(adhkarPayloadPrefix.length);
    final slot = AdhkarReminderSlot.values.where((s) => s.key == key);
    if (slot.isEmpty) return;
    onAdhkarTapped?.call(slot.first.key);
  }

  Future<void> _createChannel() async {
    final android = _android;
    await android?.createNotificationChannel(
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

  static tz.TZDateTime _now() =>
      tz.TZDateTime.now(tz.getLocation(AppConstants.timeZone));
}
