import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';

/// The kinds of notification the prayer feature schedules.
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
    required this.fullScreen,
    this.voiceId,
  });

  final int id;
  final AdhanEventKind kind;
  final Prayer prayer;

  /// Wall-clock time on the selected city's clock.
  final DateTime at;

  final PrayerNotifyMode mode;
  final bool fullScreen;
  final String? voiceId;
}

/// `yyyy-MM-dd`, the day key used in notification ids (device run stability,
/// not `String.hashCode`, which is seeded per process).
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

/// The id the snooze action posts under (one at a time, deliberately).
const int adhanSnoozeNotificationId = 0x5052A001;

/// Builds the next [days] days of adhan/reminder notifications.
///
/// Rules:
///   * a prayer whose bell is off, or whose mode is «صامت», schedules nothing;
///   * «أذان كامل» opens the full-screen adhan screen when the member allowed
///     it; Fajr also gets the strong alarm when «منبه الفجر الخاص» is on;
///   * the pre-adhan and iqama reminders are scheduled only when their minutes
///     are non-zero, and respect the same per-prayer switch;
///   * the Friday reminder is one notification on Fridays;
///   * past instants are never scheduled (they would fire immediately), so the
///     plan is always rolled forward from [now].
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
      final voiceId = prayer == Prayer.fajr
          ? settings.fajrVoiceId
          : settings.adhanVoiceId;
      // The three modes are exact: «أذان» alone can open the full-screen adhan
      // (and Fajr's own voice), «تنبيه» is a notification only, and «بدون»
      // schedules nothing. The Fajr special alarm never turns a notification-
      // only prayer into a full adhan.
      final fullScreen =
          mode == PrayerNotifyMode.adhan &&
          (settings.fullScreenAdhan ||
              settings.fajrSpecialAlarm && prayer == Prayer.fajr);
      if (!at.isBefore(now)) {
        plan.add(
          AdhanOccurrence(
            id: adhanNotificationId(AdhanEventKind.adhan, prayer, day),
            kind: AdhanEventKind.adhan,
            prayer: prayer,
            at: at,
            mode: mode,
            fullScreen: fullScreen,
            voiceId: voiceId,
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
              fullScreen: false,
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
              fullScreen: false,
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
            fullScreen: false,
          ),
        );
      }
    }
  }
  plan.sort((a, b) => a.at.compareTo(b.at));
  return plan;
}

/// Every id the feature may own around [now] — one day back through two days
/// past the planning window — so a reschedule can cancel exactly what is no
/// longer planned and leave every other notification alone.
/// Ids that were managed before but are not in [plan] any more. A reschedule
/// cancels exactly these; when only the timezone changed, the same ids are
/// re-posted (replacing in place), so no duplicate alarm can remain.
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
