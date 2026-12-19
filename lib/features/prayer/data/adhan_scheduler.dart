import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/features/prayer/application/prayer_launch.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';
import 'package:khatwa/logic/services/app_notification_bus.dart';
import 'package:timezone/timezone.dart' as tz;

/// Schedules **ordinary local notifications** for prayer times over
/// `flutter_local_notifications`. There is no call-to-prayer audio, no
/// full-screen alarm and no custom voice: every notification uses Android's
/// regular notification tone on the `prayer_notifications` channel.
class RepoAdhanScheduler implements AdhanScheduler {
  RepoAdhanScheduler({FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  static const String prayerNotificationChannelId = 'prayer_notifications';

  static bool _responseHandlerRegistered = false;
  bool _ready = false;
  PrayerSettings? _lastSettings;

  @override
  Future<void> init() async {
    if (_ready) return;
    try {
      initializePrayerTimeZones();
      if (!_responseHandlerRegistered) {
        AppNotificationBus.addHandler((response) {
          if (!isPrayerPayload(response.payload)) return;
          _handlePayload(response.payload);
        });
        _responseHandlerRegistered = true;
      }
      await AppNotificationBus.ensureInitialized(_plugin);
      await _createChannels();
      _ready = true;
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          isPrayerPayload(payload)) {
        _handlePayload(payload);
      }
    } on Object {
      _ready = false;
    }
  }

  @override
  Future<void> reschedule(PrayerSettings settings) async {
    await init();
    _lastSettings = settings;
    try {
      final now = prayerWallNow(settings);
      final plan = planAdhanNotifications(settings, now);
      final exact = await exactAlarmPermitted();
      final scheduleMode = exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      for (final occurrence in plan) {
        await _plugin.zonedSchedule(
          id: occurrence.id,
          title: _title(occurrence),
          body: _body(occurrence),
          scheduledDate: _instantFor(settings, occurrence.at),
          notificationDetails: _detailsFor(),
          payload: _payload(occurrence),
          androidScheduleMode: scheduleMode,
        );
      }
      for (final id in staleAdhanIds(plan, now)) {
        await _plugin.cancel(id: id);
      }
    } on Object {
      // Fail-soft: scheduling failure never blocks the prayer screen.
    }
  }

  @override
  Future<void> cancelAll() async {
    await init();
    try {
      final now = prayerWallNow(_lastSettings ?? PrayerSettings());
      for (final id in allManagedAdhanIds(now)) {
        await _plugin.cancel(id: id);
      }
    } on Object {
      // Fail-soft.
    }
  }

  @override
  Future<bool> exactAlarmPermitted() async {
    await init();
    try {
      return await _android?.canScheduleExactNotifications() ?? true;
    } on Object {
      return true;
    }
  }

  @override
  Future<void> requestExactAlarmPermission() async {
    await init();
    try {
      await _android?.requestExactAlarmsPermission();
    } on Object {
      // A refusal is not an error: scheduling falls back to inexact.
    }
  }

  @override
  Future<bool> notificationsPermitted() async {
    await init();
    try {
      return await _android?.areNotificationsEnabled() ?? false;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> requestNotificationPermission() async {
    await init();
    try {
      await _android?.requestNotificationsPermission();
    } on Object {
      // Fail-soft.
    }
  }

  @override
  Future<bool> batteryExemptionGranted() =>
      PrayerDevice.isIgnoringBatteryOptimizations();

  @override
  Future<void> requestBatteryExemption() =>
      PrayerDevice.requestIgnoreBatteryOptimizations();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> _createChannels() async {
    // A plain notification channel: the system's regular notification sound
    // and vibration, no alarm audio and no full-screen intent.
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        prayerNotificationChannelId,
        'تنبيهات الصلاة',
        description: 'تنبيه صوتي عادي عند دخول وقت الصلاة.',
        importance: Importance.high,
      ),
    );
  }

  NotificationDetails _detailsFor() => const NotificationDetails(
    android: AndroidNotificationDetails(
      prayerNotificationChannelId,
      'تنبيهات الصلاة',
      channelDescription: 'تنبيه صوتي عادي عند دخول وقت الصلاة.',
      importance: Importance.high,
      priority: Priority.high,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
      playSound: true,
    ),
  );

  String _title(AdhanOccurrence occurrence) => switch (occurrence.kind) {
    AdhanEventKind.adhan => 'حان وقت صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.preReminder => 'قبل صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.iqama => 'إقامة صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.friday => 'تذكير الجمعة',
  };

  String _body(AdhanOccurrence occurrence) => switch (occurrence.kind) {
    AdhanEventKind.adhan => 'حان وقت صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.preReminder => 'استعد لصلاة ${occurrence.prayer.arabic}.',
    AdhanEventKind.iqama => 'حان وقت إقامة صلاة ${occurrence.prayer.arabic}.',
    AdhanEventKind.friday => 'لا تنسَ صلاة الجمعة.',
  };

  String _payload(AdhanOccurrence occurrence) =>
      '${prayerPayloadPrefix}open:'
      '${occurrence.kind.name}:${occurrence.prayer.index}';

  tz.TZDateTime _instantFor(PrayerSettings settings, DateTime wall) {
    if (settings.useGps) {
      return tz.TZDateTime.from(
        DateTime(
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
          wall.second,
        ),
        tz.UTC,
      );
    }
    try {
      final location = tz.getLocation(settings.city.timeZone);
      return tz.TZDateTime(
        location,
        wall.year,
        wall.month,
        wall.day,
        wall.hour,
        wall.minute,
        wall.second,
      );
    } on Object {
      return tz.TZDateTime.from(
        DateTime(
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
          wall.second,
        ),
        tz.UTC,
      );
    }
  }

  static void _handlePayload(String? payload) {
    if (!isPrayerPayload(payload)) return;
    prayerLaunch.value = const PrayerLaunch();
  }
}
