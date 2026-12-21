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
    required this.adhanAt,
    required this.iqamaAt,
    required this.mode,
  });

  final int id;
  final AdhanEventKind kind;
  final Prayer prayer;

  /// Wall-clock time this notification fires, on the selected city's clock.
  final DateTime at;

  /// The prayer's adhan (entry) time that day, for the notification copy.
  final DateTime adhanAt;

  /// The app-determined iqama time that day (adhan + fixed offset).
  final DateTime iqamaAt;

  final PrayerNotifyMode mode;
}

/// 12-hour Arabic clock label, e.g. `3:04 م` — the shape the prayer screen
/// and the widgets already show.
String prayerClockLabel(DateTime t) {
  final suffix = t.hour < 12 ? 'ص' : 'م';
  var h = t.hour % 12;
  if (h == 0) h = 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} $suffix';
}

/// `10 دقائق` / `15 دقيقة` — Arabic minute agreement for the counts the
/// settings and the fixed iqama offsets actually produce.
String prayerMinutesLabel(int minutes) =>
    minutes >= 3 && minutes <= 10 ? '$minutes دقائق' : '$minutes دقيقة';

/// Title/body for one occurrence. The title names the event; the body only
/// adds new information (times), never repeats the title.
({String title, String body}) adhanNotificationCopy(AdhanOccurrence o) {
  final name = o.prayer.arabic;
  return switch (o.kind) {
    AdhanEventKind.preReminder => (
      title:
          '$name بعد '
          '${prayerMinutesLabel(o.adhanAt.difference(o.at).inMinutes)}',
      body:
          'الأذان ${prayerClockLabel(o.adhanAt)} · '
          'الإقامة ${prayerClockLabel(o.iqamaAt)}',
    ),
    AdhanEventKind.adhan => (
      title: 'حان وقت صلاة $name',
      body:
          '${prayerClockLabel(o.adhanAt)} · الإقامة بعد '
          '${prayerMinutesLabel(o.iqamaAt.difference(o.adhanAt).inMinutes)}'
          ' — حيّ على الصلاة',
    ),
    AdhanEventKind.iqama => (
      title: 'إقامة صلاة $name الآن',
      body: '${prayerClockLabel(o.iqamaAt)} · تقبّل الله صلاتك',
    ),
    AdhanEventKind.friday => (
      title: 'حان وقت صلاة الجمعة',
      body:
          '${prayerClockLabel(o.adhanAt)} · '
          'الإقامة ${prayerClockLabel(o.iqamaAt)} — حيّ على الصلاة',
    ),
  };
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
///   * the pre-prayer reminder is scheduled only when its minutes are
///     non-zero;
///   * the iqama notification fires at the app-determined fixed offset after
///     the adhan unless [PrayerSettings.iqamaAlertsEnabled] is false;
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
      final iqamaAt = at.add(
        Duration(minutes: settings.iqamaMinutesFor(prayer)),
      );
      if (!at.isBefore(now)) {
        plan.add(
          AdhanOccurrence(
            id: adhanNotificationId(AdhanEventKind.adhan, prayer, day),
            kind: AdhanEventKind.adhan,
            prayer: prayer,
            at: at,
            adhanAt: at,
            iqamaAt: iqamaAt,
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
              adhanAt: at,
              iqamaAt: iqamaAt,
              mode: PrayerNotifyMode.notification,
            ),
          );
        }
      }
      if (settings.iqamaAlertsEnabled && !iqamaAt.isBefore(now)) {
        plan.add(
          AdhanOccurrence(
            id: adhanNotificationId(AdhanEventKind.iqama, prayer, day),
            kind: AdhanEventKind.iqama,
            prayer: prayer,
            at: iqamaAt,
            adhanAt: at,
            iqamaAt: iqamaAt,
            mode: PrayerNotifyMode.notification,
          ),
        );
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
            adhanAt: at,
            iqamaAt: at.add(
              Duration(minutes: settings.iqamaMinutesFor(Prayer.dhuhr)),
            ),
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
