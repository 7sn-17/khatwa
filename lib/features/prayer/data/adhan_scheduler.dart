import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/features/prayer/application/prayer_launch.dart';
import 'package:khatwa/features/prayer/data/adhan_plan.dart';
import 'package:khatwa/features/prayer/data/adhan_player.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';
import 'package:khatwa/logic/services/app_notification_bus.dart';
import 'package:timezone/timezone.dart' as tz;

/// Real exact-alarm scheduling for the prayer feature over
/// `flutter_local_notifications`.
///
/// The plan (which prayers, next ten days, per-prayer modes, reminders) is the
/// pure [planAdhanNotifications]; this class only turns it into OS alarms:
///
///   * `exactAllowWhileIdle` when the member granted exact alarms, otherwise
///     `inexactAllowWhileIdle` (times still work, the permissions screen says
///     the truth);
///   * every occurrence is a dated one-shot with its own stable id, so a
///     reschedule cancels exactly what it no longer plans;
///   * the plugin's boot/package-replaced receivers restore the alarms after a
///     reboot or an app update;
///   * a full-screen adhan intent opens the app, where the adhan screen plays
///     the recording through the native Media3 media service (which keeps it
///     alive with the screen off).
class RepoAdhanScheduler implements AdhanScheduler {
  RepoAdhanScheduler({
    FlutterLocalNotificationsPlugin? plugin,
    AdhanVoiceStore? voices,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin(),
       _voices = voices ?? AdhanVoiceStore();

  final FlutterLocalNotificationsPlugin _plugin;
  final AdhanVoiceStore _voices;

  static const String adhanChannelId = 'prayer_adhan';
  static const String adhanFallbackChannelId = 'prayer_adhan_fallback';
  static const String alertChannelId = 'prayer_alerts';

  /// The alarm uses the system alarm sound only until the chosen recording is
  /// on the device; once stored, the app plays the real adhan.
  static bool adhanUsesFallbackSound({
    required bool fullScreen,
    required bool voiceStored,
  }) => fullScreen && !voiceStored;

  /// True whenever the full-screen path cannot play the chosen recording: the
  /// member denied full-screen permission, or the file is not stored yet. The
  /// fallback channel then uses Android's alarm sound so the alarm is never
  /// silent or a silent notification.
  static bool needsFallbackSound({
    required bool wantsFullScreen,
    required bool fullScreenAllowed,
    required bool voiceStored,
  }) => wantsFullScreen && (!fullScreenAllowed || !voiceStored);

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
          final action = response.actionId;
          if (action == 'stop') {
            unawaited(_cancelNotificationResponse(response));
            return;
          }
          if (action == 'snooze') {
            unawaited(_snoozeFromResponse(response));
            return;
          }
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
      final fullScreenAllowed = await fullScreenIntentPermitted();
      final scheduleMode = exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle;
      final storedCache = <String, bool>{};
      Future<bool> voiceStored(String? voiceId) async {
        if (voiceId == null) return false;
        final cached = storedCache[voiceId];
        if (cached != null) return cached;
        final file = await _voices.downloadedFile(voiceId);
        final value = file != null;
        storedCache[voiceId] = value;
        return value;
      }

      for (final occurrence in plan) {
        final full = occurrence.fullScreen && fullScreenAllowed;
        final fallback = needsFallbackSound(
          wantsFullScreen: occurrence.fullScreen,
          fullScreenAllowed: fullScreenAllowed,
          voiceStored: await voiceStored(occurrence.voiceId),
        );
        await _plugin.zonedSchedule(
          id: occurrence.id,
          title: _title(occurrence),
          body: _body(occurrence, fullScreenAllowed: fullScreenAllowed),
          scheduledDate: _instantFor(settings, occurrence.at),
          notificationDetails: _detailsFor(
            occurrence,
            settings,
            fallbackSound: fallback,
            effectiveFullScreen: full,
          ),
          payload: _payload(occurrence),
          androidScheduleMode: scheduleMode,
        );
      }
      for (final id in staleAdhanIds(plan, now)) {
        await _plugin.cancel(id: id);
      }
    } on Object {
      // Fail-soft: a scheduling failure never blocks the prayer screen; the
      // permissions row and the next open's reschedule are the recovery.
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
      await _plugin.cancel(id: adhanSnoozeNotificationId);
    } on Object {
      // Fail-soft.
    }
  }

  @override
  Future<void> snooze(
    Prayer prayer, {
    int minutes = 5,
    PrayerSettings? settings,
  }) async {
    await init();
    final effective = settings ?? _lastSettings ?? PrayerSettings();
    try {
      final at = tz.TZDateTime.now(tz.UTC).add(Duration(minutes: minutes));
      final voiceId = prayer == Prayer.fajr
          ? effective.fajrVoiceId
          : effective.adhanVoiceId;
      final occurrence = AdhanOccurrence(
        id: adhanSnoozeNotificationId,
        kind: AdhanEventKind.adhan,
        prayer: prayer,
        at: DateTime(at.year, at.month, at.day, at.hour, at.minute, at.second),
        mode: PrayerNotifyMode.adhan,
        fullScreen: true,
        voiceId: voiceId,
      );
      final fullScreenAllowed = await fullScreenIntentPermitted();
      final fallback = needsFallbackSound(
        wantsFullScreen: occurrence.fullScreen,
        fullScreenAllowed: fullScreenAllowed,
        voiceStored: await _voices.downloadedFile(voiceId) != null,
      );
      await _plugin.zonedSchedule(
        id: adhanSnoozeNotificationId,
        title: _title(occurrence),
        body: _body(occurrence),
        scheduledDate: at,
        notificationDetails: _detailsFor(
          occurrence,
          effective,
          fallbackSound: fallback,
          effectiveFullScreen: occurrence.fullScreen && fullScreenAllowed,
        ),
        payload: _payload(occurrence),
        androidScheduleMode: await exactAlarmPermitted()
            ? AndroidScheduleMode.exactAllowWhileIdle
            : AndroidScheduleMode.inexactAllowWhileIdle,
      );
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

  @override
  Future<bool> fullScreenIntentPermitted() async {
    // The background WorkManager engine has no MainActivity channel; there,
    // unknown must not silently downgrade every scheduled adhan to a heads-up
    // notification. Only the running Activity's explicit "false" (Android 14+
    // permission withheld) chooses the fallback path.
    return await PrayerDevice.fullScreenIntentPermittedOrNull() ?? true;
  }

  @override
  Future<void> requestFullScreenIntentPermission() =>
      PrayerDevice.requestFullScreenIntentPermission();

  Future<void> _cancelNotificationResponse(
    NotificationResponse response,
  ) async {
    try {
      final id = response.id;
      if (id != null) await _plugin.cancel(id: id);
      await _plugin.cancel(id: adhanSnoozeNotificationId);
      await _stopAdhanAudio();
    } on Object {
      // Fail-soft.
    }
  }

  Future<void> _stopAdhanAudio() async {
    try {
      await stopActiveAdhanPlayback();
      await PrayerDevice.stopFallbackAlarm();
      await PrayerDevice.stopAdhanVibration();
      await PrayerDevice.releaseWakeLock();
    } on Object {
      // The screen's own stop is the recovery.
    }
  }

  Future<void> _snoozeFromResponse(NotificationResponse response) async {
    try {
      final payload = response.payload ?? '';
      final parts = payload.split(':');
      final index = parts.length >= 3 ? int.tryParse(parts[2]) ?? 0 : 0;
      final prayer = Prayer.values[index.clamp(0, Prayer.values.length - 1)];
      await snooze(prayer, settings: _lastSettings);
    } on Object {
      // Fail-soft.
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  Future<void> _createChannels() async {
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        adhanChannelId,
        'أذان الصلاة',
        description: 'أذان كامل بشاشة كاملة عند وقت الصلاة.',
        importance: Importance.max,
        // The app itself plays the adhan through the native Media3 service; a
        // notification sound on top would double it.
        playSound: false,
        enableVibration: false,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ),
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        adhanFallbackChannelId,
        'أذان الصلاة — صوت النظام',
        description: 'يُستخدم صوت المنبه الافتراضي حتى يكتمل تنزيل صوت الأذان.',
        importance: Importance.max,
        sound: UriAndroidNotificationSound(
          'content://settings/system/alarm_alert',
        ),
        audioAttributesUsage: AudioAttributesUsage.alarm,
      ),
    );
    await _android?.createNotificationChannel(
      const AndroidNotificationChannel(
        alertChannelId,
        'تنبيهات الصلاة',
        description: 'تنبيهات قبل الأذان، والإقامة، وتذكير الجمعة.',
        importance: Importance.high,
      ),
    );
  }

  NotificationDetails _detailsFor(
    AdhanOccurrence occurrence,
    PrayerSettings settings, {
    required bool fallbackSound,
    bool? effectiveFullScreen,
  }) {
    final full = effectiveFullScreen ?? occurrence.fullScreen;
    // The channel is chosen by what the occurrence *wants* to be, not by
    // whether full-screen was allowed: when permission is withheld the
    // fallback channel still carries Android's alarm sound + actions.
    final wantsFull = occurrence.fullScreen;
    final fallback = fallbackSound;
    final useAdhanChannel = wantsFull;
    final useFallbackChannel = wantsFull && fallback;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        useAdhanChannel
            ? (useFallbackChannel ? adhanFallbackChannelId : adhanChannelId)
            : alertChannelId,
        useAdhanChannel
            ? (useFallbackChannel ? 'أذان الصلاة — صوت النظام' : 'أذان الصلاة')
            : 'تنبيهات الصلاة',
        channelDescription: useAdhanChannel
            ? (useFallbackChannel
                  ? 'صوت المنبه الافتراضي عند تعذر الأذان الكامل.'
                  : 'أذان كامل بشاشة كاملة عند وقت الصلاة.')
            : 'تنبيهات قبل الأذان، والإقامة، وتذكير الجمعة.',
        importance: useAdhanChannel ? Importance.max : Importance.high,
        priority: useAdhanChannel ? Priority.max : Priority.high,
        category: useAdhanChannel
            ? AndroidNotificationCategory.alarm
            : AndroidNotificationCategory.reminder,
        fullScreenIntent: full,
        // A full-screen adhan plays through the app's own screen (real voice
        // or the fallback ringtone); the notification must stay silent so the
        // sound never doubles. When full-screen is denied, `full` is false and
        // the fallback channel plays Android's alarm sound with actions.
        playSound: !full,
        sound: fallback && !full
            ? const UriAndroidNotificationSound(
                'content://settings/system/alarm_alert',
              )
            : null,
        enableVibration: !full && (fallback || settings.vibration),
        audioAttributesUsage: full || fallback
            ? AudioAttributesUsage.alarm
            : AudioAttributesUsage.notification,
        visibility: NotificationVisibility.public,
        actions: occurrence.kind == AdhanEventKind.adhan
            ? const <AndroidNotificationAction>[
                AndroidNotificationAction('stop', 'إيقاف'),
                AndroidNotificationAction('snooze', 'تأجيل ٥ دقائق'),
              ]
            : null,
      ),
    );
  }

  String _title(AdhanOccurrence occurrence) => switch (occurrence.kind) {
    AdhanEventKind.adhan => 'حان وقت صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.preReminder => 'قبل أذان ${occurrence.prayer.arabic}',
    AdhanEventKind.iqama => 'إقامة صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.friday => 'تذكير الجمعة',
  };

  String _body(
    AdhanOccurrence occurrence, {
    bool fullScreenAllowed = true,
  }) => switch (occurrence.kind) {
    AdhanEventKind.adhan =>
      occurrence.fullScreen && fullScreenAllowed
          ? 'أذان ${occurrence.prayer.arabic} — حيّ على الصلاة'
          : occurrence.fullScreen
          ? 'أذان ${occurrence.prayer.arabic} — اضغط لفتح شاشة الأذان'
          : 'حان وقت صلاة ${occurrence.prayer.arabic}',
    AdhanEventKind.preReminder => 'استعد لصلاة ${occurrence.prayer.arabic}.',
    AdhanEventKind.iqama => 'حان وقت إقامة صلاة ${occurrence.prayer.arabic}.',
    AdhanEventKind.friday => 'لا تنسَ صلاة الجمعة.',
  };

  String _payload(AdhanOccurrence occurrence) {
    if (occurrence.kind != AdhanEventKind.adhan) {
      return '${prayerPayloadPrefix}open:'
          '${occurrence.kind.name}:${occurrence.prayer.index}';
    }
    final voice = occurrence.voiceId ?? '';
    return '${prayerPayloadPrefix}adhan:${occurrence.prayer.index}:'
        '$voice:${occurrence.fullScreen ? 1 : 0}';
  }

  /// A wall-clock time on the selected city's clock -> the absolute instant the
  /// OS should fire. In GPS mode the wall clock is the device's own, so the
  /// device-local `DateTime` already carries the correct epoch.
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
    final parts = payload!.split(':');
    if (parts.length >= 5 && parts[1] == 'adhan') {
      final index = int.tryParse(parts[2]) ?? 0;
      final prayer = Prayer.values[index.clamp(0, Prayer.values.length - 1)];
      prayerLaunch.value = PrayerLaunch(
        kind: PrayerLaunchKind.adhan,
        prayer: prayer,
        voiceId: parts[3].isEmpty ? null : parts[3],
        fullScreen: parts[4] == '1',
      );
      return;
    }
    prayerLaunch.value = const PrayerLaunch(kind: PrayerLaunchKind.open);
  }
}
