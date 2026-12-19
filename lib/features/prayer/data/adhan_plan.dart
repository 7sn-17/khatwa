import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';

/// The kinds of notification the prayer feature schedules. All are regular
/// system notifications with the default notification tone.
enum AdhanEventKind { adhan, preReminder, iqama, friday }

/// One scheduled notification, computed without touching a plugin so the plan
/// can be tested as a pure function.
class AdhanOccurrence {
  const AdhanOccurrence({
    required this.id,
    required this.kind,
    required this.prayer,
    required this.at,
    required this.mode,
  });

  final int id;
  final AdhanEventKind kind;
  final Prayer prayer;

  /// Wall-clock time on the selected city's clock.
  final DateTime at;

  final PrayerNotifyMode mode;
}

/// `yyyy-MM-dd`, the day key used in notification ids.
String adhanDayKey(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// A stable 31-bit notification id for one `(kind, prayer, day)`.
int adhanNotificationId(AdhanEventKind kind, Prayer prayer, String dayKey) {
  final key = '${kind.name}|${prayer.name}|$dayKey';
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash & 0x7FFFFFFF;
}

/// Builds the next [days] days of prayer notification occurrences.
///
/// Rules:
///   * a prayer whose bell is off, or whose mode is «بدون», schedules nothing;
///   * a prayer in «تنبيه» mode schedules a regular notification;
///   * pre-prayer and iqama reminders are scheduled only when their minutes
///     are non-zero;
///   * the Friday reminder is one regular notification on Fridays;
///   * past instants are never scheduled.
List<AdhanOccurrence> planAdhanNotifications(
  PrayerSettings settings,
  DateTime now, {
  int days = 10,
}) {
  final plan = <AdhanOccurrence>[];
  final today = DateTime(now.year, now.month, now.day);
  for (var offset = 0; offset < days; offset++) {
    final date = DateTime(today.year, today.month, today.day + offset);
    final day = adhanDayKey(date);
    final times = calculatePrayerTimes(
      date: date,
      latitude: settings.latitude,
      longitude: settings.longitude,
      utcOffsetHours: utcOffsetHoursForSettings(settings, date),
      method: settings.method,
      madhab: settings.madhab,
      adjustments: settings.adjustments,
      highLatitudeRule: settings.highLatitudeRule,
      isRamadan: isRamadanDate(date),
    );
    for (final prayer in obligatoryPrayers) {
      if (!(settings.bellEnabled[prayer] ?? true)) continue;
      final mode =
          settings.notifyModes[prayer] ?? PrayerNotifyMode.notification;
      if (mode == PrayerNotifyMode.silent) continue;
      final at = times[prayer];
      if (!at.isBefore(now)) {
        plan.add(
          AdhanOccurrence(
            id: adhanNotificationId(AdhanEventKind.adhan, prayer, day),
            kind: AdhanEventKind.adhan,
            prayer: prayer,
            at: at,
            mode: mode,
          ),
        );
      }
      if (settings.preAdhanReminderMinutes > 0) {
        final pre = at.subtract(
          Duration(minutes: settings.preAdhanReminderMinutes),
        );
        if (!pre.isBefore(now)) {
          plan.add(
            AdhanOccurrence(
              id: adhanNotificationId(AdhanEventKind.preReminder, prayer, day),
              kind: AdhanEventKind.preReminder,
              prayer: prayer,
              at: pre,
              mode: PrayerNotifyMode.notification,
            ),
          );
        }
      }
      final iqamaMinutes = settings.iqamaMinutesFor(prayer) > 0
          ? settings.iqamaMinutesFor(prayer)
          : settings.iqamaReminderMinutes;
      if (iqamaMinutes > 0) {
        final iqama = at.add(Duration(minutes: iqamaMinutes));
        if (!iqama.isBefore(now)) {
          plan.add(
            AdhanOccurrence(
              id: adhanNotificationId(AdhanEventKind.iqama, prayer, day),
              kind: AdhanEventKind.iqama,
              prayer: prayer,
              at: iqama,
              mode: PrayerNotifyMode.notification,
            ),
          );
        }
      }
    }
    if (settings.fridayReminder && date.weekday == DateTime.friday) {
      final at = times[Prayer.dhuhr];
      if (!at.isBefore(now)) {
        plan.add(
          AdhanOccurrence(
            id: adhanNotificationId(AdhanEventKind.friday, Prayer.dhuhr, day),
            kind: AdhanEventKind.friday,
            prayer: Prayer.dhuhr,
            at: at,
            mode: PrayerNotifyMode.notification,
          ),
        );
      }
    }
  }
  plan.sort((a, b) => a.at.compareTo(b.at));
  return plan;
}

/// Ids that were managed before but are not in [plan] any more.
Set<int> staleAdhanIds(
  List<AdhanOccurrence> plan,
  DateTime now, {
  int days = 10,
}) {
  final keep = <int>{for (final occurrence in plan) occurrence.id};
  return allManagedAdhanIds(now, days: days)..removeAll(keep);
}

Set<int> allManagedAdhanIds(DateTime now, {int days = 10}) {
  final today = DateTime(now.year, now.month, now.day);
  final ids = <int>{};
  for (var offset = -1; offset <= days + 2; offset++) {
    final date = DateTime(today.year, today.month, today.day + offset);
    final day = adhanDayKey(date);
    for (final kind in AdhanEventKind.values) {
      for (final prayer in Prayer.values) {
        ids.add(adhanNotificationId(kind, prayer, day));
      }
    }
  }
  return ids;
}
