import 'package:flutter/foundation.dart';
import 'package:timezone/timezone.dart' as tz;

/// How many days the adhkar reminder plan reaches, today included.
const int kAdhkarReminderPlanDays = 3;

/// The three fixed adhkar reminder moments. No member-facing time pickers:
/// the switch turns all three on or off together.
enum AdhkarReminderSlot {
  morning(
    key: 'morning',
    title: 'أذكار الصباح',
    body: 'حان وقت أذكار الصباح — ابدأ يومك بذكر الله.',
    time: '07:00',
  ),
  evening(
    key: 'evening',
    title: 'أذكار المساء',
    body: 'حان وقت أذكار المساء — اختم نهارك بذكر الله.',
    time: '17:00',
  ),
  sleep(
    key: 'sleep',
    title: 'أذكار النوم',
    body: 'قبل أن تنام، اقرأ أذكار النوم واذكر الله.',
    time: '21:30',
  );

  const AdhkarReminderSlot({
    required this.key,
    required this.title,
    required this.body,
    required this.time,
  });

  /// Stable preference/notification key.
  final String key;

  /// Notification title (fixed Arabic copy, like the wird reminders).
  final String title;

  /// Notification body.
  final String body;

  /// Damascus wall-clock time (`HH:mm`).
  final String time;
}

/// One dated adhkar reminder occurrence.
@immutable
class AdhkarReminderOccurrence {
  /// Creates an occurrence.
  const AdhkarReminderOccurrence({
    required this.slot,
    required this.day,
    required this.at,
  });

  /// Which adhkar category this reminds about.
  final AdhkarReminderSlot slot;

  /// Damascus day key (`yyyy-MM-dd`).
  final String day;

  /// Fire instant in Damascus time.
  final tz.TZDateTime at;

  @override
  bool operator ==(Object other) =>
      other is AdhkarReminderOccurrence &&
      other.slot == slot &&
      other.day == day;

  @override
  int get hashCode => Object.hash(slot, day);
}

/// The stable id for one adhkar reminder occurrence.
///
/// Deterministic FNV-1a (never `String.hashCode`, which is seeded per process),
/// so a cold start can cancel/replace exactly the occurrences it armed before.
int adhkarReminderId(AdhkarReminderSlot slot, String day) {
  final key = 'adhkar:${slot.key}:$day';
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

/// Plans the next [days] occurrences at or after [now].
///
/// Past instants are dropped rather than armed (arming a past occurrence fires
/// immediately). Only the fixed Damascus wall-clock times are used, so the plan
/// is identical offline and on every launch.
List<AdhkarReminderOccurrence> planAdhkarReminders({
  required tz.TZDateTime now,
  int days = kAdhkarReminderPlanDays,
}) {
  final occurrences = <AdhkarReminderOccurrence>[];
  for (var offset = 0; offset < days; offset++) {
    final dayKey = _dayKey(now, offset);
    for (final slot in AdhkarReminderSlot.values) {
      final at = _at(now, offset, slot.time);
      if (!at.isAfter(now)) continue;
      occurrences.add(
        AdhkarReminderOccurrence(slot: slot, day: dayKey, at: at),
      );
    }
  }
  return occurrences;
}

String _dayKey(DateTime day, int offset) {
  final shifted = DateTime(day.year, day.month, day.day + offset);
  return '${shifted.year.toString().padLeft(4, '0')}-'
      '${shifted.month.toString().padLeft(2, '0')}-'
      '${shifted.day.toString().padLeft(2, '0')}';
}

tz.TZDateTime _at(tz.TZDateTime now, int offset, String hhmm) {
  final parts = hhmm.split(':');
  final hour = int.tryParse(parts[0]) ?? 0;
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
