import 'package:khatwa/features/prayer/data/services.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

bool _timeZonesReady = false;

/// Initialises the IANA timezone database used for DST-correct prayer times.
/// Safe and cheap to call more than once; the package keeps a single database.
void initializePrayerTimeZones() {
  if (_timeZonesReady) return;
  try {
    tz_data.initializeTimeZones();
    _timeZonesReady = true;
  } on Object {
    // Already initialised (or unavailable): the caller falls back to the
    // city's standard offset, never to a crash.
  }
}

/// The UTC offset in hours for [date] in the IANA [zone].
///
/// Resolved at midday of the date, which is never inside a DST transition
/// hour, so London is +1 in July and 0 in January. Falls back to [fallback]
/// only when the zone is unknown.
double utcOffsetHoursForZone(
  String zone,
  DateTime date, {
  double fallback = 3,
}) {
  initializePrayerTimeZones();
  try {
    final location = tz.getLocation(zone);
    final local = tz.TZDateTime(location, date.year, date.month, date.day, 12);
    return local.timeZoneOffset.inMinutes / 60;
  } on Object {
    return fallback;
  }
}

/// The device's own UTC offset for [date] (used in GPS mode).
double deviceUtcOffsetHours(DateTime date) =>
    DateTime(date.year, date.month, date.day, 12).timeZoneOffset.inMinutes / 60;

/// The DST-correct UTC offset for [date] under the member's current settings:
/// the selected city's IANA zone, or the device's own zone in GPS mode.
double utcOffsetHoursForSettings(PrayerSettings settings, DateTime date) {
  if (settings.useGps) return deviceUtcOffsetHours(date);
  return utcOffsetHoursForZone(
    settings.city.timeZone,
    date,
    fallback: settings.city.utcOffsetHours,
  );
}

/// "Now" on the location's wall clock.
///
/// The calculation engine returns wall-clock times for the selected city, so
/// every comparison (next prayer, countdown, the day a mark belongs to) must
/// be made on the same wall clock. In GPS mode that is the device's own clock;
/// in city mode the device's instant is converted to the city's zone — which
/// is what keeps travel and DST honest.
DateTime prayerWallNow(PrayerSettings settings) {
  if (settings.useGps) return DateTime.now();
  try {
    final now = tz.TZDateTime.now(tz.getLocation(settings.city.timeZone));
    return DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute,
      now.second,
    );
  } on Object {
    return DateTime.now();
  }
}
