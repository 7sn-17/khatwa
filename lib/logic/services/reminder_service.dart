import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

/// Schedules the device's own daily wird reminders (Stage C, 4.1–4.9).
///
/// A thin, testable wrapper over `flutter_local_notifications`, in the shape of
/// `lib/logic/services/push_service.dart`. The three times are Damascus
/// wall-clock times: `AppConstants.timeZone` is the app's only time authority,
/// so the fire instant is built in that zone whatever the phone's own timezone
/// is.
///
/// Nothing here touches the network, and every failure is swallowed — a device
/// where the plugin is unavailable must still open the app. The reminder copy
/// is Arabic and fixed here on purpose: a notification is scheduled with no
/// `BuildContext`, the same reason `AppConstants.shareTextAr` lives off the
/// l10n pipeline.
class ReminderService {
  /// Creates the service over the device's own reminder store.
  ///
  /// [plugin] is injectable for tests; the real one is used otherwise.
  ReminderService(this._store, {FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final ReminderPrefsStore _store;
  final FlutterLocalNotificationsPlugin _plugin;

  static const String _channelId = 'wird_reminders';
  static const String _channelName = 'تذكيرات الورد';
  static const String _channelDescription = 'تذكير يومي بورد القرآن.';

  static const List<ReminderSlot> _silencedOnFinish = [
    ReminderSlot.afternoon,
    ReminderSlot.evening,
  ];

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  bool _ready = false;
  bool _exactAllowed = true;
  bool _lastClamped = false;

  /// Whether the last sync had to pull a stored time back into its slot's band;
  /// when true the sub-screen tells the member in one line.
  bool get lastSyncClamped => _lastClamped;

  /// Whether the OS last allowed the app to schedule exact alarms.
  bool get exactAllowed => _exactAllowed;

  /// Prepares the timezone database and the plugin. Safe to call repeatedly,
  /// and never throws: an unavailable plugin is not fatal, the whole feature is
  /// fail-soft.
  Future<void> init() async {
    if (_ready) return;
    try {
      tz.initializeTimeZones();
      await _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('ic_notification'),
        ),
      );
      await _createChannel();
      _ready = true;
    } on Object {
      _ready = false;
    }
  }

  /// Asks for the notification permission (Android 13+).
  ///
  /// The sub-screen calls this on its first open — never at app start. Returns
  /// whether the permission is on; never throws.
  Future<bool> requestPermission() async {
    await init();
    try {
      final granted = await _android?.requestNotificationsPermission();
      return granted ?? false;
    } on Object {
      return false;
    }
  }

  /// Whether notifications are currently allowed, **without prompting**.
  ///
  /// The sub-screen asks the OS once, behind its own explanation; every later
  /// open uses this quiet check, so the member is told the truth without the
  /// system dialog being raised a second time. Never throws.
  Future<bool> notificationsAllowed() async {
    await init();
    try {
      final allowed = await _android?.areNotificationsEnabled();
      return allowed ?? false;
    } on Object {
      return false;
    }
  }

  /// Whether the OS currently allows exact alarms, refreshing [exactAllowed].
  ///
  /// A device that does not expose the check (older Android, where exact alarms
  /// are always allowed) reports true.
  Future<bool> exactAlarmsAllowed() async {
    await init();
    try {
      final allowed = await _android?.canScheduleExactNotifications();
      _exactAllowed = allowed ?? true;
    } on Object {
      _exactAllowed = true;
    }
    return _exactAllowed;
  }

  /// Opens the system screen where the member grants exact-alarm access.
  ///
  /// A refusal is not an error: scheduling then falls back to an inexact mode.
  Future<void> requestExactAlarmsPermission() async {
    await init();
    try {
      await _android?.requestExactAlarmsPermission();
    } on Object {
      // A denied or unavailable permission must never reach the UI.
    }
  }

  /// Cancels this app's reminders and reschedules every group the store knows.
  ///
  /// Idempotent and safe on every launch; it resets the clamped flag so the
  /// sub-screen reads the state of the run it just caused.
  /// [groupIds] is the member's current groups, when the caller has them (the
  /// launch reschedule and the master switch do). They are remembered, so a
  /// launch that cannot read them still reschedules without a network call;
  /// with no list, the store's own known ids are used.
  ///
  /// Cancelling first is what makes it idempotent **and** what stops a group
  /// the member has left from keeping its alarms: everything is cancelled, then
  /// only the groups that still exist are scheduled.
  Future<void> syncAll({List<String>? groupIds}) async {
    await init();
    _lastClamped = false;
    try {
      final live = groupIds ?? _store.knownGroupIds();
      final liveSet = live.toSet();
      if (groupIds != null) {
        for (final groupId in live) {
          await _store.rememberGroup(groupId);
        }
      }
      if (!_store.isMasterEnabled()) {
        await _cancelGroups(_store.knownGroupIds());
        await _plugin.cancel(id: testNotificationId);
        return;
      }
      final exact = await exactAlarmsAllowed();
      // Arm first, cancel after. A slot's id is deterministic, so arming it
      // again simply replaces its own alarm — there is nothing to clear first.
      // The old order cancelled every notification up front, so a process that
      // died in between left the device with **no** reminders at all, which is
      // the most likely way the day-end warning went missing.
      for (final groupId in live) {
        await _scheduleGroup(groupId, exact: exact);
      }
      // A group the member has left keeps its alarms otherwise: cancel only
      // what is no longer theirs, and never anything that is not ours.
      for (final groupId in _store.knownGroupIds()) {
        if (!liveSet.contains(groupId)) await _cancelGroup(groupId);
      }
    } on Object {
      // Fail-soft: a scheduling failure never surfaces or blocks the app.
    }
  }

  /// Reschedules one group after its settings changed, and records the group.
  ///
  /// Its reminders are cancelled first, so a new time or switch takes effect at
  /// once.
  Future<void> syncGroup(String groupId) async {
    await init();
    _lastClamped = false;
    try {
      await _cancelGroup(groupId);
      await _store.rememberGroup(groupId);
      if (!_store.isMasterEnabled()) return;
      final exact = await exactAlarmsAllowed();
      await _scheduleGroup(groupId, exact: exact);
    } on Object {
      // Fail-soft, as above.
    }
  }

  /// Cancels every reminder this app has scheduled.
  ///
  /// By its **own ids**, never the plugin's blanket `cancelAll()`, which would
  /// also sweep notifications that are not ours.
  Future<void> cancelAll() async {
    await init();
    try {
      await _cancelGroups(_store.knownGroupIds());
      await _plugin.cancel(id: testNotificationId);
    } on Object {
      // Fail-soft.
    }
  }

  /// Silences today's afternoon and evening reminders for [groupId] once its
  /// wird is finished; the morning one is left alone.
  ///
  /// The plugin has no "skip today" schedule — a daily reminder is one
  /// repeating alarm — so today's is cancelled and tomorrow's is armed again in
  /// its place: the reminder stays alive without nagging tonight. The finish is
  /// remembered for the day, so a cold start before midnight cannot re-arm it.
  Future<void> onWirdCompleted(String groupId) async {
    await init();
    try {
      await _store.setCompletedOn(groupId, _todayKey());
      for (final slot in _silencedOnFinish) {
        await _plugin.cancel(id: notificationId(groupId, slot));
      }
      if (!_store.isMasterEnabled()) return;
      await _rearmForTomorrow(groupId);
    } on Object {
      // Fail-soft.
    }
  }

  /// Re-arms the afternoon and evening reminders after an undo.
  ///
  /// A slot whose time is still ahead today is armed for today; one already
  /// past is left where it is, so a past instant is never scheduled (which
  /// would fire at once) and tomorrow's arm is never pulled forward.
  Future<void> onWirdUndone(String groupId) async {
    await init();
    try {
      await _store.setCompletedOn(groupId, null);
      if (!_store.isMasterEnabled()) return;
      final exact = await exactAlarmsAllowed();
      for (final slot in _silencedOnFinish) {
        final time = _effectiveTime(groupId, slot);
        final when = _todayAt(time);
        if (when == null) continue;
        await _schedule(groupId: groupId, slot: slot, when: when, exact: exact);
      }
    } on Object {
      // Fail-soft.
    }
  }

  /// The stable notification id for one `(groupId, slot)` pair.
  ///
  /// Dart's own `String.hashCode` is not stable across runs — it is seeded per
  /// process — so an id built from it would change every launch and leave
  /// orphaned alarms behind. This hand-rolled FNV-1a hash of the pair is
  /// deterministic, and folded into a positive 31-bit int, the range the
  /// plugin's notification ids live in. A timestamp is never used.
  static int notificationId(String groupId, ReminderSlot slot) {
    final key = '$groupId:${slot.key}';
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  /// The id the settings screen's «تجربة الإشعار» button posts under.
  ///
  /// Deliberately outside the `(group, slot)` space and never swept by a
  /// reschedule: a test the member asked for must not be cancelled by ordinary
  /// housekeeping. Only signing out clears it.
  static const int testNotificationId = 0x7FFF0001;

  /// Posts the test notification, on the very channel the real reminders use.
  ///
  /// That is the point of the test: it proves the channel, the permission and
  /// the sound, not just that the plugin is reachable. Never throws.
  Future<void> showTest() async {
    await init();
    try {
      await _plugin.show(
        id: testNotificationId,
        title: 'اختبار الإشعارات',
        body: 'إن وصلتك هذه، فتذكيرات وِردك تعمل على هذا الجهاز.',
        notificationDetails: _details,
      );
    } on Object {
      // Fail-soft, like everything else here.
    }
  }

  Future<void> _rearmForTomorrow(String groupId) async {
    final exact = await exactAlarmsAllowed();
    for (final slot in _silencedOnFinish) {
      final time = _effectiveTime(groupId, slot);
      await _schedule(
        groupId: groupId,
        slot: slot,
        when: _tomorrowAt(time),
        exact: exact,
        // A **one-shot** for tomorrow, deliberately not a repeating alarm:
        // with `matchDateTimeComponents: DateTimeComponents.time` the plugin
        // ignores the date and arms the next *time-of-day* match — which, when
        // the member finishes at 20:00 and the evening slot is 22:00, is
        // **tonight**. That is exactly how a finished member kept getting the
        // «لم تُتمّ وِردك بعد» warning. Tomorrow's single reminder still
        // without opening the app; the daily repeat itself is restored by the
        // next launch (syncAll), by which time "the next 22:00" is genuinely
        // tomorrow.
        repeat: false,
      );
    }
  }

  Future<void> _scheduleGroup(String groupId, {required bool exact}) async {
    if (!_store.isGroupEnabled(groupId)) {
      // A switched-off group must not keep an alarm from before the switch.
      await _cancelGroup(groupId);
      return;
    }
    // A wird finished today already silenced today's afternoon and evening
    // reminders; arm them for tomorrow so a cold start the same day cannot
    // bring them back and nag a member who is done.
    //
    // Tomorrow's arm is a one-shot on purpose: a *repeating* alarm matches the
    // next time-of-day, so arming it "for tomorrow" before tonight's slot has
    // passed would fire it tonight. The daily repeat is restored by the next
    // next launch, by which time the next 22:00 really is tomorrow (see
    // _rearmForTomorrow).
    final completedToday = _store.completedOn(groupId) == _todayKey();
    for (final slot in ReminderSlot.values) {
      final time = _effectiveTime(groupId, slot);
      final silenced = completedToday && _silencedOnFinish.contains(slot);
      await _schedule(
        groupId: groupId,
        slot: slot,
        when: silenced ? _tomorrowAt(time) : _nextAt(time),
        exact: exact,
        repeat: !silenced,
      );
    }
  }

  Future<void> _cancelGroup(String groupId) async {
    for (final slot in ReminderSlot.values) {
      await _plugin.cancel(id: notificationId(groupId, slot));
    }
  }

  Future<void> _cancelGroups(List<String> groupIds) async {
    for (final groupId in groupIds) {
      await _cancelGroup(groupId);
    }
  }

  Future<void> _schedule({
    required String groupId,
    required ReminderSlot slot,
    required tz.TZDateTime when,
    required bool exact,
    bool repeat = true,
  }) => _plugin.zonedSchedule(
    id: notificationId(groupId, slot),
    title: _title(slot),
    body: _body(slot),
    scheduledDate: when,
    notificationDetails: _details,
    androidScheduleMode: exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle,
    // Repeat daily at the same wall-clock time, so the reminder still arrives
    // on a day the member does not open the app. Omitted for the one-shot
    // "tomorrow only" arm a finished wird leaves behind — with it, the plugin
    // would match the *next* time-of-day instead, i.e. tonight (see
    // _rearmForTomorrow).
    matchDateTimeComponents: repeat ? DateTimeComponents.time : null,
  );

  Future<void> _createChannel() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _channelId,
        _channelName,
        description: _channelDescription,
        importance: Importance.high,
      ),
    );
  }

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  /// The stored time for [slot], pulled back into the slot's band when needed.
  ///
  /// An out-of-band time falls back to the band's start — the morning floor is
  /// 06:00 — and [lastSyncClamped] records that it happened. The stored value
  /// itself is never changed here.
  String _effectiveTime(String groupId, ReminderSlot slot) {
    final stored = _store.time(groupId, slot);
    final clamped = _clampToBand(stored, slot);
    if (clamped != stored) _lastClamped = true;
    return clamped;
  }

  static String _clampToBand(String hhmm, ReminderSlot slot) {
    final value = _minutes(hhmm);
    if (value < _minutes(slot.minTime) || value > _minutes(slot.maxTime)) {
      return slot.minTime;
    }
    return hhmm;
  }

  /// The next Damascus instant at [time]: today when still ahead, else
  /// tomorrow.
  tz.TZDateTime _nextAt(String time) => _todayAt(time) ?? _tomorrowAt(time);

  /// Today's Damascus instant at [time], or null once it has passed.
  tz.TZDateTime? _todayAt(String time) {
    final location = tz.getLocation(AppConstants.timeZone);
    final now = tz.TZDateTime.now(location);
    final minutes = _minutes(time);
    final when = tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day,
      minutes ~/ 60,
      minutes % 60,
    );
    return when.isAfter(now) ? when : null;
  }

  /// Tomorrow's Damascus instant at [time].
  tz.TZDateTime _tomorrowAt(String time) {
    final location = tz.getLocation(AppConstants.timeZone);
    final now = tz.TZDateTime.now(location);
    final minutes = _minutes(time);
    return tz.TZDateTime(
      location,
      now.year,
      now.month,
      now.day + 1,
      minutes ~/ 60,
      minutes % 60,
    );
  }

  /// Today's Damascus date as `yyyy-MM-dd`, the shape the store keeps.
  static String _todayKey() {
    final location = tz.getLocation(AppConstants.timeZone);
    final now = tz.TZDateTime.now(location);
    final month = now.month.toString().padLeft(2, '0');
    final day = now.day.toString().padLeft(2, '0');
    return '${now.year}-$month-$day';
  }

  /// The notification copy each slot posts (Arabic, like the rest of the app).
  static String _title(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => 'وِرد اليوم',
    ReminderSlot.afternoon => 'تذكير: وِردك لم يكتمل',
    ReminderSlot.evening => 'أنهِ وردك قبل أن ينتهي اليوم',
  };

  static String _body(ReminderSlot slot) => switch (slot) {
    ReminderSlot.morning => 'حان وقت وردك — اقرأه بهدوء.',
    ReminderSlot.afternoon => 'ما زالت صفحات اليوم بانتظارك، أكمِلها.',
    ReminderSlot.evening => 'بقي وقت قليل وينتهي اليوم، ولم تُتمّ وِردك بعد.',
  };

  /// A time from `HH:mm` in minutes past midnight; unreadable input is 0.
  static int _minutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return 0;
    final hour = int.tryParse(parts[0]) ?? 0;
    final minute = int.tryParse(parts[1]) ?? 0;
    return hour * 60 + minute;
  }
}
