/// Agreed Adhkar time windows: once per window, not per Gregorian day.
///
/// A window's anchor day is the day it started. Sleep (Isha→Fajr) and Isha
/// after-prayer cross midnight while keeping the same anchor, so completion at
/// 11:50 PM stays complete after midnight until Fajr. After-prayer windows
/// follow each prayer until the next prayer starts; pre-prayer readings never
/// count for a later prayer.
library;

/// The five prayer times for one wall-clock date in the prayer location.
class AdhkarPrayerDay {
  /// Creates prayer times for one day.
  const AdhkarPrayerDay({
    required this.fajr,
    required this.dhuhr,
    required this.asr,
    required this.maghrib,
    required this.isha,
  });

  /// Fajr.
  final DateTime fajr;

  /// Dhuhr.
  final DateTime dhuhr;

  /// Asr.
  final DateTime asr;

  /// Maghrib.
  final DateTime maghrib;

  /// Isha.
  final DateTime isha;

  /// Looks up one prayer by its key.
  DateTime operator [](String prayer) => switch (prayer) {
    'fajr' => fajr,
    'dhuhr' => dhuhr,
    'asr' => asr,
    'maghrib' => maghrib,
    'isha' => isha,
    _ => fajr,
  };
}

/// Returns the five prayer times for a calendar day (wall clock).
typedef AdhkarPrayerDayLookup = AdhkarPrayerDay Function(DateTime day);

/// One resolved, active Adhkar window.
class AdhkarWindow {
  /// Creates a resolved window.
  const AdhkarWindow({
    required this.category,
    required this.progressKey,
    required this.anchorDay,
    required this.windowKey,
    required this.start,
    required this.end,
    this.prayerKey,
  });

  /// Server/local category (`waking`, `morning`, `evening`, `sleep`,
  /// `after_prayer`).
  final String category;

  /// Local progress category key (`waking`, `morning`, `evening`, `sleep`,
  /// `after_prayer:fajr` …).
  final String progressKey;

  /// Prayer key for after-prayer windows.
  final String? prayerKey;

  /// The date the window started; this is the local progress day key.
  final DateTime anchorDay;

  /// Stable window identity (`sleep:2026-12-31`, `after_prayer:isha:...`).
  final String windowKey;

  /// First instant inside the window (inclusive).
  final DateTime start;

  /// First instant outside the window (exclusive).
  final DateTime end;

  /// Whether [at] is inside this window.
  bool contains(DateTime at) => !at.isBefore(start) && at.isBefore(end);
}

/// A clock and prayer lookup for resolving windows.
class AdhkarWindowClock {
  /// Creates a clock.
  const AdhkarWindowClock({required this.now, required this.timesFor});

  /// Current wall-clock time in the prayer location.
  final DateTime Function() now;

  /// Prayer times for a calendar day in the same wall-clock frame.
  final AdhkarPrayerDayLookup timesFor;

  /// The active window for a progress key (`sleep`, `waking`, …,
  /// `after_prayer:fajr`), or null outside its agreed window.
  AdhkarWindow? activeForProgressKey(String progressKey) =>
      activeAdhkarWindowForProgressKey(
        progressKey: progressKey,
        at: now(),
        timesFor: timesFor,
      );

  /// The active window for a category (`after_prayer` resolves the current
  /// prayer), or null.
  AdhkarWindow? activeForCategory(String category) =>
      activeAdhkarWindowForCategory(
        category: category,
        at: now(),
        timesFor: timesFor,
      );
}

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String _dayKey(DateTime day) {
  final m = day.month.toString().padLeft(2, '0');
  final d = day.day.toString().padLeft(2, '0');
  return '${day.year.toString().padLeft(4, '0')}-$m-$d';
}

DateTime _at(DateTime day, int hour, [int minute = 0]) =>
    DateTime(day.year, day.month, day.day, hour, minute);

const List<String> _prayerOrder = <String>[
  'fajr',
  'dhuhr',
  'asr',
  'maghrib',
  'isha',
];

DateTime _nextPrayer(String prayer, DateTime day, AdhkarPrayerDayLookup t) {
  switch (prayer) {
    case 'fajr':
      return t(day).dhuhr;
    case 'dhuhr':
      return t(day).asr;
    case 'asr':
      return t(day).maghrib;
    case 'maghrib':
      return t(day).isha;
    default:
      return t(_dateOnly(day.add(const Duration(days: 1)))).fajr;
  }
}

AdhkarWindow _window({
  required String category,
  required String progressKey,
  required String? prayerKey,
  required DateTime anchorDay,
  required DateTime start,
  required DateTime end,
}) {
  final keyPart = prayerKey == null ? category : 'after_prayer:$prayerKey';
  return AdhkarWindow(
    category: category,
    progressKey: progressKey,
    prayerKey: prayerKey,
    anchorDay: _dateOnly(anchorDay),
    windowKey: '$keyPart:${_dayKey(anchorDay)}',
    start: start,
    end: end,
  );
}

/// Resolves the active window for a category (`waking`, `morning`, `evening`,
/// `sleep`, `after_prayer`) at [at].
AdhkarWindow? activeAdhkarWindowForCategory({
  required String category,
  required DateTime at,
  required AdhkarPrayerDayLookup timesFor,
}) {
  final today = _dateOnly(at);
  final yesterday = _dateOnly(today.subtract(const Duration(days: 1)));
  final tomorrow = _dateOnly(today.add(const Duration(days: 1)));
  final todayTimes = timesFor(today);
  final tomorrowTimes = timesFor(tomorrow);
  final yesterdayTimes = timesFor(yesterday);

  switch (category) {
    case 'waking':
      final window = _window(
        category: 'waking',
        progressKey: 'waking',
        prayerKey: null,
        anchorDay: today,
        start: todayTimes.fajr,
        end: _at(today, 9),
      );
      return window.contains(at) ? window : null;
    case 'morning':
      final window = _window(
        category: 'morning',
        progressKey: 'morning',
        prayerKey: null,
        anchorDay: today,
        start: todayTimes.fajr,
        end: _at(today, 18),
      );
      return window.contains(at) ? window : null;
    case 'evening':
      if (!at.isBefore(_at(today, 18))) {
        final window = _window(
          category: 'evening',
          progressKey: 'evening',
          prayerKey: null,
          anchorDay: today,
          start: _at(today, 18),
          end: tomorrowTimes.fajr,
        );
        return window.contains(at) ? window : null;
      }
      if (at.isBefore(todayTimes.fajr)) {
        final window = _window(
          category: 'evening',
          progressKey: 'evening',
          prayerKey: null,
          anchorDay: yesterday,
          start: _at(yesterday, 18),
          end: todayTimes.fajr,
        );
        return window.contains(at) ? window : null;
      }
      return null;
    case 'sleep':
      if (!at.isBefore(todayTimes.isha)) {
        final window = _window(
          category: 'sleep',
          progressKey: 'sleep',
          prayerKey: null,
          anchorDay: today,
          start: todayTimes.isha,
          end: tomorrowTimes.fajr,
        );
        return window.contains(at) ? window : null;
      }
      if (at.isBefore(todayTimes.fajr)) {
        final window = _window(
          category: 'sleep',
          progressKey: 'sleep',
          prayerKey: null,
          anchorDay: yesterday,
          start: yesterdayTimes.isha,
          end: todayTimes.fajr,
        );
        return window.contains(at) ? window : null;
      }
      return null;
    case 'after_prayer':
      for (final prayer in _prayerOrder.reversed) {
        final window = _activeAfterPrayerWindow(
          prayer: prayer,
          at: at,
          timesFor: timesFor,
        );
        if (window != null) return window;
      }
      return null;
    default:
      return null;
  }
}

AdhkarWindow? _activeAfterPrayerWindow({
  required String prayer,
  required DateTime at,
  required AdhkarPrayerDayLookup timesFor,
}) {
  final today = _dateOnly(at);
  final yesterday = _dateOnly(today.subtract(const Duration(days: 1)));
  for (final anchor in <DateTime>[today, yesterday]) {
    // Only Isha of yesterday can still be active after midnight; checking
    // yesterday generally is harmless because its earlier windows have ended.
    if (anchor == yesterday && prayer != 'isha') continue;
    final times = timesFor(anchor);
    final start = times[prayer];
    final end = _nextPrayer(prayer, anchor, timesFor);
    if (!at.isBefore(start) && at.isBefore(end)) {
      return _window(
        category: 'after_prayer',
        progressKey: 'after_prayer:$prayer',
        prayerKey: prayer,
        anchorDay: anchor,
        start: start,
        end: end,
      );
    }
  }
  return null;
}

/// Resolves the active window for a local progress key
/// (`waking`, `morning`, `evening`, `sleep`, `after_prayer:fajr`).
AdhkarWindow? activeAdhkarWindowForProgressKey({
  required String progressKey,
  required DateTime at,
  required AdhkarPrayerDayLookup timesFor,
}) {
  if (progressKey.startsWith('after_prayer:')) {
    final prayer = progressKey.substring('after_prayer:'.length);
    if (!_prayerOrder.contains(prayer)) return null;
    return _activeAfterPrayerWindow(prayer: prayer, at: at, timesFor: timesFor);
  }
  return activeAdhkarWindowForCategory(
    category: progressKey,
    at: at,
    timesFor: timesFor,
  );
}

/// The logical anchor day for a category at [at] when merging local progress
/// (daytime groups are today; night-crossing groups keep yesterday before
/// Fajr). Used for optimistic local completion projection.
DateTime adhkarLogicalAnchor({
  required String progressKey,
  required DateTime at,
  required AdhkarPrayerDayLookup timesFor,
}) {
  final today = _dateOnly(at);
  final yesterday = _dateOnly(today.subtract(const Duration(days: 1)));
  final beforeFajr = at.isBefore(timesFor(today).fajr);
  if (progressKey.startsWith('after_prayer:')) {
    final prayer = progressKey.substring('after_prayer:'.length);
    return prayer == 'isha' && beforeFajr ? yesterday : today;
  }
  if (progressKey == 'sleep' || progressKey == 'evening') {
    return beforeFajr ? yesterday : today;
  }
  return today;
}
