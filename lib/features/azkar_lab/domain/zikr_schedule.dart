/// Optional reminder schedules for an Azkar entry.
///
/// The lab only **models** a schedule; it never schedules an operating-system
/// notification. Device-local reminders are a production concern (the app's
/// `ReminderService`) and are out of scope here — these types are the seam a
/// future integration would hang its scheduling behaviour from, and nothing
/// more.
library;

/// A time of day in the member's own clock, with no timezone attached.
///
/// The production app stores and compares times as `HH:mm` in Damascus time and
/// only converts to a twelve-hour clock for display; the lab keeps the same
/// shape so a future entry can be scheduled without a conversion step.
class AzkarTimeOfDay {
  /// Creates a time of day.
  const AzkarTimeOfDay(this.hour, this.minute);

  /// The hour in 24-hour form, `0`–`23`.
  final int hour;

  /// The minute, `0`–`59`.
  final int minute;

  @override
  bool operator ==(Object other) =>
      other is AzkarTimeOfDay && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() =>
      'AzkarTimeOfDay(${hour.toString().padLeft(2, '0')}:'
      '${minute.toString().padLeft(2, '0')})';
}

/// An optional reminder schedule attached to one entry.
///
/// Modelled only: the lab draws no notification and asks for no permission, so
/// this can be carried by the content model without any runtime behaviour.
/// [times] is copied to an unmodifiable list at construction, so a caller can
/// never mutate a record's schedule after the fact.
class ZikrSchedule {
  /// Creates a schedule.
  ZikrSchedule({required List<AzkarTimeOfDay> times, this.enabled = true})
    : times = List<AzkarTimeOfDay>.unmodifiable(times);

  /// The times the entry would be reminded at (unmodifiable).
  final List<AzkarTimeOfDay> times;

  /// Whether the schedule is active. Defaults to on, as in the product.
  final bool enabled;

  @override
  bool operator ==(Object other) =>
      other is ZikrSchedule &&
      other.enabled == enabled &&
      _timesEqual(other.times, times);

  @override
  int get hashCode => Object.hash(enabled, Object.hashAll(times));

  @override
  String toString() => 'ZikrSchedule(${times.length} times, enabled: $enabled)';
}

bool _timesEqual(List<AzkarTimeOfDay> a, List<AzkarTimeOfDay> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
