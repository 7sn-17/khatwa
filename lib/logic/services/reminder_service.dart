import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/media/battery_optimization.dart';
import 'package:khatwa/logic/services/app_notification_bus.dart';
import 'package:khatwa/logic/services/reminder_plan.dart';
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
/// **Every reminder is its own dated one-shot** ([planReminders]). A repeating
/// alarm is deliberately *not* used: the plugin's repeating form — a
/// `matchDateTimeComponents` daily repeat — matches the next **time-of-day**,
/// not the date, so an alarm armed "for tomorrow" before tonight's slot passes
/// fires tonight. Worse, a fired notification cannot read the wird, so nothing
/// on the device could stop a repeating evening warning from arriving on a day
/// the member had already finished — which is exactly the bug this shape
/// removes. One occurrence per `(group, slot, day)` has its own id, so today's
/// day-end warning is cancelled by exactly its id, and tomorrow's is left be.
///
/// Nothing here touches the network, and every failure is swallowed — a device
/// where the plugin is unavailable must open the app. The reminder copy is
/// Arabic and fixed here on purpose: a notification is scheduled with no
/// `BuildContext`, the same reason `AppConstants.shareTextAr` lives off l10n
/// pipeline.
class ReminderService {
  /// Creates the service over the device's own reminder store.
  ///
  /// [plugin] is injectable for tests; the real one is used otherwise.
  ReminderService(this._store, {FlutterLocalNotificationsPlugin? plugin})
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final ReminderPrefsStore _store;
  final FlutterLocalNotificationsPlugin _plugin;

  // A fresh channel identity: Android freezes a channel's importance/sound at
  // creation, so an old low/silent `wird_reminders` channel on an existing
  // install cannot be raised in place. The `_v2` channel is born at max
  // importance with sound and vibration.
  static const String _channelId = 'wird_reminders_v2';
  static const String _channelName = 'تذكيرات الورد';
  static const String _channelDescription = 'تذكير يومي بورد القرآن.';

  static const NotificationDetails _details = NotificationDetails(
    android: AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.reminder,
      visibility: NotificationVisibility.public,
    ),
  );

  bool _ready = false;
  bool _handlerRegistered = false;
  bool _exactAllowed = true;
  bool _lastClamped = false;

  /// Called when the member taps a reminder, with the group it named (null for
  /// a tap that named none).
  ///
  /// The service never navigates: it is logic, and the shell owns the router.
  /// The provider sets this to hand the request to `OpenToday`, the same value
  /// a tapped **push** uses, so both roads reach Today the one way.
  void Function(String? groupId)? onReminderTapped;

  /// The schedule last applied, per group, so a reconcile that changes nothing
  /// does not repeat the scheduler calls. Never consulted by a launch sync,
  /// which must re-arm regardless (see [_applyGroup]).
  final Map<String, String> _applied = {};

  /// Whether the last sync had to pull a stored time back into its slot's band;
  /// when true the sub-screen tells the member in one line.
  bool get lastSyncClamped => _lastClamped;

  /// Whether the OS last allowed the app to schedule exact alarms.
  bool get exactAllowed => _exactAllowed;

  /// Prepares the timezone database and the plugin. Safe to call again, and
  /// never throws: an unavailable plugin is not fatal, the whole feature is
  /// fail-soft.
  Future<void> init() async {
    if (_ready) return;
    try {
      tz.initializeTimeZones();
      // The prayer feature initialises the same plugin for its own alarms, so
      // one shared bus owns the single response callback and every feature
      // filters its own payloads. A prayer payload is never a group id.
      if (!_handlerRegistered) {
        AppNotificationBus.addHandler((response) {
          final payload = response.payload;
          if (payload == null ||
              isPrayerPayload(payload) ||
              isAdhkarPayload(payload) ||
              isReturnPayload(payload)) {
            return;
          }
          onReminderTapped?.call(payload.isEmpty ? null : payload);
        });
        _handlerRegistered = true;
      }
      await AppNotificationBus.ensureInitialized(_plugin);
      await _createChannel();
      _ready = true;
      // A cold start from a tapped reminder: the tap happened before the shell
      // existed, so the request is handed on now and the shell consumes it the
      // moment it is up.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final launched = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) &&
          launched != null &&
          !isPrayerPayload(launched) &&
          !isAdhkarPayload(launched) &&
          !isReturnPayload(launched)) {
        onReminderTapped?.call(launched.isEmpty ? null : launched);
      }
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

  /// Whether Android currently exempts Khatwa from battery optimisation.
  ///
  /// The reminder screen reads this on open and again on resume, so the
  /// «توفير الطاقة» card disappears as soon as the member grants the
  /// exemption in the system dialog instead of lingering as a dead prompt.
  Future<bool> batteryOptimizationIgnored() => BatteryOptimization.isIgnoring();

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

  /// Reschedules every group the store knows, and the member's current ones.
  ///
  /// Idempotent and safe on every launch; it resets the clamped flag so the
  /// sub-screen reads the state of the run it just caused. [groupIds] is the
  /// member's current groups, when the caller has them (the launch reschedule
  /// and the master switch do). They are remembered, so a launch that cannot
  /// read them still reschedules without a network call; with no list, the
  /// store's own known ids are used.
  ///
  /// Each group is armed from its own day, then the days it no longer needs are
  /// cancelled — never the plugin's blanket cancel, which is what could wipe
  /// reminders that are not ours.
  Future<void> syncAll({
    List<String>? groupIds,
    Map<String, int>? groupStreaks,
    Map<String, String>? groupNames,
  }) async {
    await init();
    _lastClamped = false;
    try {
      final live = groupIds ?? _store.knownGroupIds();
      if (groupIds != null) {
        for (final groupId in live) {
          await _store.rememberGroup(groupId);
          await _store.setStreakSnapshot(
            groupId,
            groupStreak: groupStreaks?[groupId],
            groupName: groupNames?[groupId],
          );
        }
      }
      if (!_store.isMasterEnabled()) {
        await _cancelGroups(_store.knownGroupIds());
        await _cancelGroup(kUserReminderKey);
        await _cancelGroup(kDeviceEveningKey);
        await _plugin.cancel(id: testNotificationId);
        return;
      }
      final exact = await exactAlarmsAllowed();
      // A member with **no** group known yet — a fresh install, or a launch
      // that cannot read them — still gets their reminders: one user-level set
      // that opens Today, rather than a master switch that says «مفعّلة» while
      // nothing is armed at all.
      final keys = reminderKeysFor(live);
      for (final key in keys) {
        await _applyGroup(key, exact: exact, force: true);
      }
      await _applyDeviceEvening(exact: exact, groupIds: live);
      // Cancel what is no longer the member's: a group they left, and the
      // user-level set once a real group is known — otherwise both would fire
      // and the member would be told twice.
      for (final key in <String>{..._store.knownGroupIds(), kUserReminderKey}) {
        if (!keys.contains(key)) await _cancelGroup(key);
      }
    } on Object {
      // Fail-soft: a scheduling failure never surfaces or blocks the app.
    }
  }

  /// Updates one group's streak snapshot and re-arms the device evening
  /// warning so its wording reflects the latest personal/group streak.
  Future<void> updateStreakSnapshot(
    String groupId, {
    int? personalStreak,
    int? groupStreak,
    String? groupName,
    String? day,
  }) async {
    await init();
    try {
      await _store.setStreakSnapshot(
        groupId,
        personalStreak: personalStreak,
        groupStreak: groupStreak,
        groupName: groupName,
        day: day,
      );
      final exact = await exactAlarmsAllowed();
      await _applyDeviceEvening(exact: exact);
    } on Object {
      // Fail-soft: a wording refresh is never worth a visible failure.
    }
  }

  /// Reschedules one group after its settings changed, and records the group.
  Future<void> syncGroup(String groupId) async {
    await init();
    _lastClamped = false;
    try {
      await _store.rememberGroup(groupId);
      if (!_store.isMasterEnabled()) {
        await _cancelGroup(groupId);
        return;
      }
      final exact = await exactAlarmsAllowed();
      await _applyGroup(groupId, exact: exact, force: true);
      await _applyDeviceEvening(exact: exact);
    } on Object {
      // Fail-soft, as above.
    }
  }

  /// Arms or cancels one group's reminders against the day's **real** state.
  ///
  /// The app calls this every time it (re)reads today's wird — a cold start, a
  /// resume, a Realtime update, a finish made on **another device**, or an
  /// offline finish that has only now synced — because a notification cannot
  /// read the wird when it fires, so the only safe moment is while the
  /// app is here looking at the answer. [todayCompleted] is authoritative, and
  /// it is remembered too, so a later marker-only reschedule agrees with it.
  Future<void> reconcile(String groupId, {required bool todayCompleted}) async {
    await init();
    _lastClamped = false;
    try {
      await _store.rememberGroup(groupId);
      if (!_store.isMasterEnabled()) {
        await _cancelGroup(groupId);
        return;
      }
      final exact = await exactAlarmsAllowed();
      await _applyGroup(groupId, exact: exact, completedToday: todayCompleted);
      await _applyDeviceEvening(exact: exact);
    } on Object {
      // Fail-soft: a reminder is never worth a visible failure.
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
      await _cancelGroup(kUserReminderKey);
      await _cancelGroup(kDeviceEveningKey);
      await _plugin.cancel(id: testNotificationId);
      _applied.clear();
    } on Object {
      // Fail-soft.
    }
  }

  /// Drops today's afternoon and day-end warnings for [groupId] once its wird
  /// is finished; the morning one is left alone and tomorrow's are armed.
  ///
  /// The finish is remembered for the day too, so a cold start before midnight
  /// cannot re-arm what the day's own finish already silenced.
  Future<void> onWirdCompleted(String groupId) async {
    await init();
    _lastClamped = false;
    try {
      final exact = await exactAlarmsAllowed();
      await _applyGroup(
        groupId,
        exact: exact,
        completedToday: true,
        force: true,
      );
      await _applyDeviceEvening(exact: exact);
    } on Object {
      // Fail-soft.
    }
  }

  /// Re-arms today's afternoon and day-end reminders after an undo.
  ///
  /// A slot whose time is already past today is simply left out — the planner
  /// never arms a past instant, which would fire the moment it is scheduled.
  Future<void> onWirdUndone(String groupId) async {
    await init();
    _lastClamped = false;
    try {
      final exact = await exactAlarmsAllowed();
      await _applyGroup(
        groupId,
        exact: exact,
        completedToday: false,
        force: true,
      );
      await _applyDeviceEvening(exact: exact);
    } on Object {
      // Fail-soft.
    }
  }

  /// The stable notification id for one `(groupId, slot, day)`.
  ///
  /// Dart's own `String.hashCode` is not stable across runs — it is seeded per
  /// process — so an id built from it would change every launch and leave
  /// orphaned alarms behind. This hand-rolled FNV-1a hash of the triple is
  /// deterministic, and folded into a positive 31-bit int, the range the
  /// plugin's notification ids live in. A timestamp is never used, and the day
  /// is part of the key so each day's occurrence is cancelled on its own.
  static int notificationId(String groupId, ReminderSlot slot, String day) {
    final key = '$groupId:${slot.key}:$day';
    var hash = 0x811c9dc5;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash & 0x7FFFFFFF;
  }

  /// The id the settings screen's «تجربة الإشعار» button posts under.
  ///
  /// Deliberately outside the `(group, slot, day)` space and never swept by a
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

  /// Brings one group's scheduled reminders to exactly what its day needs.
  ///
  /// When [completedToday] is given it is the authority (and is remembered);
  /// otherwise the day's finish is read from the store, which is the
  /// device-local witness written by [onWirdCompleted]. Occurrences are armed
  /// **before** anything is cancelled — arming an occurrence replaces its own
  /// dated id, so a process killed in the middle leaves a reminder too many,
  /// never none at all.
  ///
  /// [force] re-arms even when the plan is unchanged. Every launch passes it,
  /// because a force-stop drops a process's alarms and only the launch can
  /// notice; the frequent reconciles do not, so an unchanged day costs no
  /// scheduler calls.
  Future<void> _applyGroup(
    String groupId, {
    required bool exact,
    bool? completedToday,
    bool force = false,
  }) async {
    final now = _now();
    final completed =
        completedToday ?? _store.completedOn(groupId) == reminderDayKey(now);
    if (completedToday != null) {
      final marker = completedToday ? reminderDayKey(now) : null;
      if (_store.completedOn(groupId) != marker) {
        await _store.setCompletedOn(groupId, marker);
      }
    }
    final planned = planReminders(
      groupId: groupId,
      now: now,
      completedToday: completed,
      enabled: (slot) =>
          (groupId == kUserReminderKey || slot != ReminderSlot.evening) &&
          _store.isGroupEnabled(groupId) &&
          _store.isSlotEnabled(groupId, slot),
      timeOf: (slot) => _effectiveTime(groupId, slot),
    );
    // Everything that shapes the alarm set, so "unchanged" is safe to trust.
    final signature = [
      'exact=$exact',
      'done=$completed',
      for (final occurrence in planned)
        '${occurrence.slot.key}@${occurrence.at.toIso8601String()}',
    ].join('|');
    if (!force && _applied[groupId] == signature) return;
    final plannedIds = <int>{
      for (final occurrence in planned)
        notificationId(groupId, occurrence.slot, occurrence.day),
    };
    for (final occurrence in planned) {
      await _scheduleOccurrence(occurrence, exact: exact);
    }
    for (final day in _managedDays(now)) {
      for (final slot in ReminderSlot.values) {
        final id = notificationId(groupId, slot, day);
        if (!plannedIds.contains(id)) await _plugin.cancel(id: id);
      }
    }
    _applied[groupId] = signature;
  }

  /// The days whose ids this device may be holding, oldest first.
  ///
  /// One day back — a plan made yesterday can still own today — through the end
  /// of the plan window. An id outside this range cannot have been armed by any
  /// recent run, and an occurrence in the past has already been delivered and
  /// dropped by the OS.
  Iterable<String> _managedDays(tz.TZDateTime now) sync* {
    for (var offset = -1; offset <= kReminderPlanDays; offset++) {
      yield reminderDayKey(now, offset);
    }
  }

  /// Arms the one device-wide day-end warning from the still-unfinished groups.
  ///
  /// Called after every group reconcile. The occurrence's id is not group
  /// scoped, so two groups can never produce two 10 PM alerts. When every
  /// group is finished, the warning is cancelled.
  Future<void> _applyDeviceEvening({
    required bool exact,
    List<String>? groupIds,
  }) async {
    final now = _now();
    final today = reminderDayKey(now);
    final candidates = <String, String>{};
    final ids = groupIds ?? _store.knownGroupIds();
    for (final groupId in ids) {
      if (groupId.isEmpty) continue;
      if (!_store.isGroupEnabled(groupId)) continue;
      if (!_store.isSlotEnabled(groupId, ReminderSlot.evening)) continue;
      if (_store.completedOn(groupId) == today) continue;
      candidates[groupId] = _effectiveTime(groupId, ReminderSlot.evening);
    }
    final planned = planDeviceEvening(now: now, unfinishedGroups: candidates);
    final plannedIds = <int>{
      for (final occurrence in planned)
        notificationId(occurrence.groupId, occurrence.slot, occurrence.day),
    };
    var bestPersonal = 0;
    var bestGroup = 0;
    String? bestGroupName;
    final todayKey = reminderDayKey(now);
    for (final groupId in candidates.keys) {
      if (_store.streakDay(groupId) != todayKey) continue;
      final personal = _store.personalStreak(groupId);
      if (personal > bestPersonal) bestPersonal = personal;
      final group = _store.groupStreak(groupId);
      if (group > bestGroup) {
        bestGroup = group;
        bestGroupName = _store.groupName(groupId);
      }
    }
    final copy = eveningWarningCopy(
      personalStreak: bestPersonal,
      groupStreak: bestGroup,
      groupName: bestGroupName,
    );
    for (final occurrence in planned) {
      final todayOccurrence = occurrence.day == today;
      await _scheduleOccurrence(
        occurrence,
        exact: exact,
        title: todayOccurrence ? copy.title : null,
        body: todayOccurrence ? copy.body : null,
      );
    }
    for (final day in _managedDays(now)) {
      final id = notificationId(kDeviceEveningKey, ReminderSlot.evening, day);
      if (!plannedIds.contains(id)) await _plugin.cancel(id: id);
    }
  }

  Future<void> _scheduleOccurrence(
    ReminderOccurrence occurrence, {
    required bool exact,
    String? title,
    String? body,
  }) => _plugin.zonedSchedule(
    id: notificationId(occurrence.groupId, occurrence.slot, occurrence.day),
    title: title ?? _title(occurrence.slot),
    body: body ?? _body(occurrence.slot),
    scheduledDate: occurrence.at,
    notificationDetails: _details,
    // The group travels with the tap, so the shell opens **that** group's wird
    // rather than whichever one happened to be selected.
    payload: occurrence.groupId == kDeviceEveningKey ? '' : occurrence.groupId,
    androidScheduleMode: exact
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle,
    // No `matchDateTimeComponents` here: this is a dated one-shot, not a
    // repeating time-of-day alarm. Repeats are what let a finished day be
    // warned at.
  );

  Future<void> _cancelGroup(String groupId) async {
    for (final day in _managedDays(_now())) {
      for (final slot in ReminderSlot.values) {
        await _plugin.cancel(id: notificationId(groupId, slot, day));
      }
    }
  }

  Future<void> _cancelGroups(List<String> groupIds) async {
    for (final groupId in groupIds) {
      await _cancelGroup(groupId);
    }
  }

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
        importance: Importance.max,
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

  /// Damascus "now" — the app's only time authority.
  static tz.TZDateTime _now() =>
      tz.TZDateTime.now(tz.getLocation(AppConstants.timeZone));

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
