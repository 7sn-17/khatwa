import 'package:shared_preferences/shared_preferences.dart';

/// The three daily reminder moments, with the band each one may fall in.
///
/// The product keeps the reminders inside waking hours: a morning reminder that
/// opens the day's wird, an afternoon nudge, and an evening warning. The band
/// is the one source of truth the sub-screen's pickers and the scheduler both
/// read, so a stored time can never quietly drift outside what the product
/// allows.
enum ReminderSlot {
  /// The morning reminder, no earlier than the 06:00 floor.
  morning(
    key: 'morning',
    defaultTime: '06:00',
    minTime: '06:00',
    maxTime: '11:00',
  ),

  /// The afternoon nudge.
  afternoon(
    key: 'afternoon',
    defaultTime: '16:00',
    minTime: '13:00',
    maxTime: '18:00',
  ),

  /// The day-end warning, before the day turns: armed only while today's wird
  /// is still unfinished, and worded as the last call to finish it.
  evening(
    key: 'evening',
    defaultTime: '22:00',
    minTime: '21:30',
    maxTime: '23:00',
  );

  ReminderSlot({
    required this.key,
    required this.defaultTime,
    required this.minTime,
    required this.maxTime,
  });

  /// The stable key used in the preference key and the notification id.
  final String key;

  /// The `HH:mm` time used until the member picks another one.
  final String defaultTime;

  /// The earliest `HH:mm` this slot may hold.
  final String minTime;

  /// The latest `HH:mm` this slot may hold.
  final String maxTime;
}

/// The device's own reminder settings (Stage C, 3.6).
///
/// The reminders are the device's now: nothing about them — the times, the
/// on/off switches, or which groups have one — is stored or decided on the
/// server. Keeping them here lets a cold start reschedule without the network,
/// and lets signing out forget them in one place.
class ReminderPrefsStore {
  /// Creates a store over the app's preferences.
  ReminderPrefsStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _prefix = 'reminder_';
  static const String _masterKey = 'reminder_master_enabled';
  static const String _adhkarKey = 'reminder_adhkar_enabled';
  static const String _knownGroupsKey = 'reminder_known_groups_v1';
  static const String _batteryNoteKey = 'reminder_battery_note_dismissed';

  /// Whether reminders are switched on at all.
  ///
  /// **On by default**: a daily wird reminder is the app's whole point, and a
  /// member who never opens this sub-screen was getting nothing. The app asks
  /// for the notification permission (with its own explainer first) so the
  /// switch is never on while nothing can actually arrive.
  bool isMasterEnabled() => _preferences.getBool(_masterKey) ?? true;

  /// Switches the master reminder switch.
  Future<void> setMasterEnabled(bool enabled) =>
      _preferences.setBool(_masterKey, enabled);

  /// Whether the three local adhkar reminders are switched on.
  ///
  /// On by default, like the wird reminder switch; one switch owns all three
  /// categories and none of them is configurable individually.
  bool isAdhkarReminderEnabled() => _preferences.getBool(_adhkarKey) ?? true;

  /// Persists the adhkar reminder switch.
  Future<void> setAdhkarReminderEnabled(bool enabled) =>
      _preferences.setBool(_adhkarKey, enabled);

  /// Whether reminders are on for [groupId] (on by default once the master is).
  bool isGroupEnabled(String groupId) =>
      _preferences.getBool(_groupEnabledKey(groupId)) ?? true;

  /// Switches reminders for [groupId] and remembers the group.
  Future<void> setGroupEnabled(String groupId, bool enabled) async {
    await _preferences.setBool(_groupEnabledKey(groupId), enabled);
    await rememberGroup(groupId);
  }

  /// Whether one slot is switched on for [groupId].
  ///
  /// On by default, and a *slot* switch sits under the group's own switch: the
  /// day-end warning can be turned off on its own without losing the morning
  /// reminder, which is what the settings screen offers.
  bool isSlotEnabled(String groupId, ReminderSlot slot) =>
      _preferences.getBool(_slotEnabledKey(groupId, slot)) ?? true;

  /// Switches one slot for [groupId] and remembers the group.
  Future<void> setSlotEnabled(
    String groupId,
    ReminderSlot slot,
    bool enabled,
  ) async {
    await _preferences.setBool(_slotEnabledKey(groupId, slot), enabled);
    await rememberGroup(groupId);
  }

  /// The `HH:mm` time for [groupId] in [slot], or the slot's default.
  String time(String groupId, ReminderSlot slot) =>
      _preferences.getString(_timeKey(groupId, slot)) ?? slot.defaultTime;

  /// Stores the `HH:mm` time for [groupId] in [slot] and remembers the group.
  Future<void> setTime(String groupId, ReminderSlot slot, String hhmm) async {
    await _preferences.setString(_timeKey(groupId, slot), hhmm);
    await rememberGroup(groupId);
  }

  /// The groups this store has seen, so a cold start can reschedule them
  /// without asking the server.
  List<String> knownGroupIds() =>
      _preferences.getStringList(_knownGroupsKey) ?? const <String>[];

  /// Records [groupId] as known so it survives a restart.
  Future<void> rememberGroup(String groupId) async {
    final known = knownGroupIds();
    if (known.contains(groupId)) return;
    await _preferences.setStringList(_knownGroupsKey, [...known, groupId]);
  }

  /// The Damascus day (`yyyy-MM-dd`) [groupId]'s wird was last finished on, or
  /// null. Device-local, so a cold start does not re-arm a reminder the day's
  /// own finish already silenced.
  String? completedOn(String groupId) =>
      _preferences.getString(_completedKey(groupId));

  /// Records the day [groupId] was finished, or clears it when [day] is null.
  Future<void> setCompletedOn(String groupId, String? day) async {
    await rememberGroup(groupId);
    if (day == null) {
      await _preferences.remove(_completedKey(groupId));
      return;
    }
    await _preferences.setString(_completedKey(groupId), day);
  }

  /// The last known personal streak for [groupId] on this device.
  int personalStreak(String groupId) =>
      _preferences.getInt(_personalStreakKey(groupId)) ?? 0;

  /// The last known group streak for [groupId] on this device.
  int groupStreak(String groupId) =>
      _preferences.getInt(_groupStreakKey(groupId)) ?? 0;

  /// The last known group name for [groupId] on this device.
  String? groupName(String groupId) =>
      _preferences.getString(_groupNameKey(groupId));

  /// The Damascus day the personal/group streak snapshot was taken, or null.
  String? streakDay(String groupId) =>
      _preferences.getString(_streakDayKey(groupId));

  /// Records the streak snapshot used to word the device's pre-break evening
  /// alert. Any argument left null keeps its stored value.
  Future<void> setStreakSnapshot(
    String groupId, {
    int? personalStreak,
    int? groupStreak,
    String? groupName,
    String? day,
  }) async {
    await rememberGroup(groupId);
    if (personalStreak != null) {
      await _preferences.setInt(_personalStreakKey(groupId), personalStreak);
    }
    if (groupStreak != null) {
      await _preferences.setInt(_groupStreakKey(groupId), groupStreak);
    }
    if (groupName != null) {
      await _preferences.setString(_groupNameKey(groupId), groupName);
    }
    if (day != null) {
      await _preferences.setString(_streakDayKey(groupId), day);
    }
  }

  /// Whether the member dismissed the battery-optimisation note on the
  /// reminders sub-screen (Stage C, 4.7).
  ///
  /// False until the note is dismissed, so it is shown on the sub-screen's
  /// first open; once dismissed the choice sticks, and it is forgotten with
  /// the rest of the reminders on sign-out.
  bool batteryNoteDismissed() => _preferences.getBool(_batteryNoteKey) ?? false;

  /// Records that the battery-optimisation note was dismissed.
  Future<void> setBatteryNoteDismissed(bool dismissed) =>
      _preferences.setBool(_batteryNoteKey, dismissed);

  /// Forgets every reminder this device holds — used when signing out.
  Future<void> clearAll() async {
    final keys = _preferences
        .getKeys()
        .where((key) => key.startsWith(_prefix))
        .toList();
    for (final key in keys) {
      await _preferences.remove(key);
    }
  }

  String _groupEnabledKey(String groupId) => '$_prefix${groupId}_enabled';

  String _slotEnabledKey(String groupId, ReminderSlot slot) =>
      '$_prefix${groupId}_${slot.key}_enabled';

  String _timeKey(String groupId, ReminderSlot slot) =>
      '$_prefix${groupId}_${slot.key}';

  String _completedKey(String groupId) => '$_prefix${groupId}_completed_on';

  String _personalStreakKey(String groupId) =>
      '$_prefix${groupId}_personal_streak';

  String _groupStreakKey(String groupId) => '$_prefix${groupId}_group_streak';

  String _groupNameKey(String groupId) => '$_prefix${groupId}_group_name';

  String _streakDayKey(String groupId) => '$_prefix${groupId}_streak_day';
}
