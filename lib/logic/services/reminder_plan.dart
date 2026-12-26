import 'package:flutter/foundation.dart';
import 'package:khatwa/logic/services/reminder_prefs_store.dart';
import 'package:timezone/timezone.dart' as tz;

/// How many days a plan reaches, today included.
///
/// Three days (today and the next two) is what keeps a reminder arriving across
/// a weekend the member never opens the app, while still small enough that one
/// reconciliation is a handful of scheduler calls.
const int kReminderPlanDays = 3;

/// The slots a finished wird silences for the rest of its own day.
///
/// The day-end warning is the point: a member who has finished must never be
/// told to finish. The morning reminder is untouched — by the time it fires the
/// next day, the wird it opens is a fresh one.
const Set<ReminderSlot> kSilencedOnCompletion = {
  ReminderSlot.afternoon,
  ReminderSlot.evening,
};

/// The key the **user-level** reminders wear when no group is known yet.
///
/// Not a group id — there is none — but a stable key, so those occurrences get
/// deterministic ids like any other and can be cancelled as a set. Their
/// payload is empty, which the tap reads as «just open Today».
const String kUserReminderKey = '';

/// The device-level day-end warning's key.
///
/// The evening slot is **one notification for the device**, not one per group:
/// a member in two groups used to receive two 10 PM alerts with the same
/// meaning (owner's report, 2026-12-18). The morning and afternoon reminders
/// stay per group; only the day-end warning is merged.
const String kDeviceEveningKey = '__evening__';

/// The keys one device must hold reminders under.
///
/// The member's own groups, each getting a set that can open **that** group's
/// wird — or, with none known, the single [kUserReminderKey] set. The second
/// case is the whole point: a fresh install, or a launch that cannot read the
/// groups yet, must still schedule at the documented defaults rather than leave
/// a master switch that says «مفعّلة» while nothing at all is armed.
List<String> reminderKeysFor(List<String> groupIds) =>
    groupIds.isEmpty ? const <String>[kUserReminderKey] : groupIds;

/// One reminder the device must post: one slot, for one group, on one Damascus
/// day.
///
/// The day is carried so the scheduler's id is date-scoped: cancelling today's
/// day-end warning can never touch tomorrow's.
@immutable
class ReminderOccurrence {
  /// Creates an [ReminderOccurrence].
  const ReminderOccurrence({
    required this.groupId,
    required this.slot,
    required this.day,
    required this.at,
  });

  /// The group this reminder belongs to.
  final String groupId;

  /// Which of the day's reminders this is.
  final ReminderSlot slot;

  /// The Damascus day it belongs to, as `yyyy-MM-dd`.
  final String day;

  /// The instant it fires, in Damascus time.
  final tz.TZDateTime at;

  @override
  bool operator ==(Object other) =>
      other is ReminderOccurrence &&
      other.groupId == groupId &&
      other.slot == slot &&
      other.day == day;

  @override
  int get hashCode => Object.hash(groupId, slot, day);

  @override
  String toString() => '${slot.key} $day for $groupId';
}

/// Plans the one device-wide day-end warning.
///
/// [unfinishedGroups] maps a group id to its stored evening time, and contains
/// only groups whose reminders and evening slot are on and whose wird is still
/// unfinished today. The earliest time wins; an empty map plans nothing. The
/// occurrence carries [kDeviceEveningKey], so every group shares one
/// notification id and the tap opens Today rather than a single group.
List<ReminderOccurrence> planDeviceEvening({
  required tz.TZDateTime now,
  required Map<String, String> unfinishedGroups,
  int days = kReminderPlanDays,
}) {
  if (unfinishedGroups.isEmpty) return const <ReminderOccurrence>[];
  final times = unfinishedGroups.values.toList()
    ..sort((a, b) => _minutes(a).compareTo(_minutes(b)));
  final time = times.first;
  return planReminders(
    groupId: kDeviceEveningKey,
    now: now,
    completedToday: false,
    enabled: (slot) => slot == ReminderSlot.evening,
    timeOf: (_) => time,
    days: days,
  );
}

/// The words one device-wide evening warning carries.
typedef ReminderCopy = ({String title, String body});

/// The evening warning, made streak-aware when the member has a streak to
/// protect. The same single device-wide notification is used (never one per
/// group), so the member is warned once before midnight; if both streaks are
/// live, the personal streak leads and the group streak is mentioned.
ReminderCopy eveningWarningCopy({
  required int personalStreak,
  required int groupStreak,
  String? groupName,
}) {
  String days(int n) => n == 1 ? 'يوم واحد' : '$n أيام';
  if (personalStreak > 0) {
    final extra = groupStreak > 0 ? '، وسلسلة المجموعة كذلك' : '';
    return (
      title: 'سلسلتك في خطر',
      body:
          'لم تُنهِ ورد اليوم بعد — أنهِه قبل منتصف الليل حتى لا تنكسر '
          'سلسلتك (${days(personalStreak)})$extra.',
    );
  }
  if (groupStreak > 0) {
    final name = groupName?.trim();
    final who = name == null || name.isEmpty
        ? 'المجموعة'
        : '«\u2068$name\u2069»';
    return (
      title: 'سلسلة المجموعة في خطر',
      body:
          'لم تُنهِ ورد اليوم بعد — أنهِه قبل منتصف الليل حتى لا تتأثر '
          'سلسلة $who (${days(groupStreak)}).',
    );
  }
  return (
    title: 'أنهِ وردك قبل أن ينتهي اليوم',
    body: 'بقي وقت قليل وينتهي اليوم، ولم تُتمّ وِردك بعد.',
  );
}

int _minutes(String hhmm) {
  final parts = hhmm.split(':');
  if (parts.length != 2) return 0;
  return (int.tryParse(parts[0]) ?? 0) * 60 + (int.tryParse(parts[1]) ?? 0);
}

/// The Damascus `yyyy-MM-dd` key for a day, [offset] days from [day].
///
/// Pure date arithmetic: the calendar rolls the month and year over for us, so
/// the last day of a month needs no special case.
String reminderDayKey(DateTime day, [int offset = 0]) {
  final shifted = DateTime(day.year, day.month, day.day + offset);
  return '${shifted.year.toString().padLeft(4, '0')}-'
      '${shifted.month.toString().padLeft(2, '0')}-'
      '${shifted.day.toString().padLeft(2, '0')}';
}

/// The exact reminders one group needs right now.
///
/// Pure — the clock, the switches and today's true state all arrive as
/// parameters — for one reason: a fired notification cannot read the wird, so
/// the rule that keeps a day-end warning off a finished day has to be decided
/// **here**, ahead of time, and be provable in a test.
///
/// [completedToday] must be the **authoritative** state, never a guess. When it
/// is true, today's [kSilencedOnCompletion] slots are left out entirely rather
/// than armed and hoped against. [days] counts today as day 0.
List<ReminderOccurrence> planReminders({
  required String groupId,
  required tz.TZDateTime now,
  required bool completedToday,
  required bool Function(ReminderSlot slot) enabled,
  required String Function(ReminderSlot slot) timeOf,
  int days = kReminderPlanDays,
}) {
  final occurrences = <ReminderOccurrence>[];
  for (var offset = 0; offset < days; offset++) {
    final day = reminderDayKey(now, offset);
    for (final slot in ReminderSlot.values) {
      if (!enabled(slot)) continue;
      if (offset == 0 &&
          completedToday &&
          kSilencedOnCompletion.contains(slot)) {
        continue;
      }
      final at = _at(now, offset, timeOf(slot));
      // A past instant is never scheduled: it would fire at once if armed,
      // which is a notification for a time that has already gone.
      if (!at.isAfter(now)) continue;
      occurrences.add(
        ReminderOccurrence(groupId: groupId, slot: slot, day: day, at: at),
      );
    }
  }
  return occurrences;
}

/// The Damascus instant [offset] days from [now] at the wall-clock `HH:mm`
/// [hhmm], built in [now]'s own zone so a slot is a local time, never UTC.
tz.TZDateTime _at(tz.TZDateTime now, int offset, String hhmm) {
  final parts = hhmm.split(':');
  final hour = parts.isNotEmpty ? int.tryParse(parts[0]) ?? 0 : 0;
  final minute = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return tz.TZDateTime(
    now.location,
    now.year,
    now.month,
    now.day + offset,
    hour,
    minute,
  );
}
