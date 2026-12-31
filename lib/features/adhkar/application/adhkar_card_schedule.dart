/// When each adhkar group appears on the Today card, and which one wins when
/// two windows overlap.
///
/// Pure time logic: the caller passes the prayer times from the app's own
/// calculation and a completion predicate from the single adhkar state source.
/// No network, no device timezone assumption beyond the wall-clock frame the
/// prayer controller already uses.
library;

/// Which adhkar group the card currently shows.
enum AdhkarCardState { waking, morning, evening, sleep, afterPrayer }

/// The five prayer keys used for per-prayer after-prayer adhkar.
const List<String> kAdhkarPrayerKeys = <String>[
  'fajr',
  'dhuhr',
  'asr',
  'maghrib',
  'isha',
];

/// Arabic prayer names for the after-prayer card subtitle.
const Map<String, String> kAdhkarPrayerNames = <String, String>{
  'fajr': 'الفجر',
  'dhuhr': 'الظهر',
  'asr': 'العصر',
  'maghrib': 'المغرب',
  'isha': 'العشاء',
};

/// One resolved card slot: its state, local progress key and optional prayer.
class AdhkarCardSlot {
  /// Creates a slot.
  const AdhkarCardSlot({
    required this.state,
    required this.progressKey,
    this.prayerKey,
  });

  /// Visual/state category.
  final AdhkarCardState state;

  /// Local progress key (`waking`, `morning`, `after_prayer:fajr`, ...).
  final String progressKey;

  /// Prayer key for [AdhkarCardState.afterPrayer].
  final String? prayerKey;
}

/// How long after-prayer adhkar stay on the card for Dhuhr/Asr/Maghrib/Isha.
const Duration kAfterPrayerCardWindow = Duration(hours: 1);

/// The fixed morning start after waking adhkar end.
const int kMorningStartHour = 9;

/// The fixed evening start.
const int kEveningStartHour = 18;

DateTime _onDay(
  DateTime now,
  DateTime? t,
  int fallbackHour, [
  int fallbackMinute = 0,
]) {
  if (t == null) {
    return DateTime(now.year, now.month, now.day, fallbackHour, fallbackMinute);
  }
  return DateTime(now.year, now.month, now.day, t.hour, t.minute, t.second);
}

/// The current prayer whose after-prayer adhkar belong to "now" when opened
/// from عُدّة (the latest prayer that has already entered today).
String currentAfterPrayerKey(
  DateTime now, {
  DateTime? fajr,
  DateTime? dhuhr,
  DateTime? asr,
  DateTime? maghrib,
  DateTime? isha,
}) {
  final times = <String, DateTime>{
    'fajr': _onDay(now, fajr, 4),
    'dhuhr': _onDay(now, dhuhr, 12),
    'asr': _onDay(now, asr, 15),
    'maghrib': _onDay(now, maghrib, 18, 30),
    'isha': _onDay(now, isha, 20),
  };
  for (final key in kAdhkarPrayerKeys.reversed) {
    if (!now.isBefore(times[key]!)) return key;
  }
  // Before Fajr the night belongs to the previous Isha.
  return 'isha';
}

/// Resolves the card slot at [now].
///
/// Priority: active after-prayer window (Fajr stays to sunrise; others one
/// hour after the adhan), then waking (Fajr–09:00), then sleep (after the Isha
/// window until Fajr), then secondary morning/evening. A completed group is
/// skipped so the card advances immediately; if everything available is
/// completed, the natural current slot is returned (the card shows its
/// completed look).
AdhkarCardSlot adhkarCardSlotFor({
  required DateTime now,
  DateTime? fajr,
  DateTime? sunrise,
  DateTime? dhuhr,
  DateTime? asr,
  DateTime? maghrib,
  DateTime? isha,
  bool Function(String progressKey)? isCompleted,
}) {
  bool done(String key) => isCompleted?.call(key) ?? false;
  final fajrTime = _onDay(now, fajr, 4);
  final sunriseTime = _onDay(now, sunrise, 6);
  final dhuhrTime = _onDay(now, dhuhr, 12);
  final asrTime = _onDay(now, asr, 15);
  final maghribTime = _onDay(now, maghrib, 18, 30);
  final ishaTime = _onDay(now, isha, 20);
  final morningStart = DateTime(
    now.year,
    now.month,
    now.day,
    kMorningStartHour,
  );
  final eveningStart = DateTime(
    now.year,
    now.month,
    now.day,
    kEveningStartHour,
  );
  final sleepStart = ishaTime.add(kAfterPrayerCardWindow);
  final prayerTimes = <String, DateTime>{
    'fajr': fajrTime,
    'dhuhr': dhuhrTime,
    'asr': asrTime,
    'maghrib': maghribTime,
    'isha': ishaTime,
  };

  AdhkarCardSlot afterPrayer(String prayer) => AdhkarCardSlot(
    state: AdhkarCardState.afterPrayer,
    progressKey: 'after_prayer:$prayer',
    prayerKey: prayer,
  );
  bool activeAfterPrayer(String prayer) {
    final start = prayerTimes[prayer]!;
    if (now.isBefore(start)) return false;
    if (prayer == 'fajr') return now.isBefore(sunriseTime);
    return now.isBefore(start.add(kAfterPrayerCardWindow));
  }

  // 1. Active after-prayer windows, latest prayer first.
  for (final prayer in kAdhkarPrayerKeys.reversed) {
    if (activeAfterPrayer(prayer) && !done('after_prayer:$prayer')) {
      return afterPrayer(prayer);
    }
  }

  final fajrWindow = !now.isBefore(fajrTime) && now.isBefore(sunriseTime);
  final fajrDoneBeforeSunrise = fajrWindow && done('after_prayer:fajr');

  // 2. Waking: Fajr → 09:00. Completing Fajr after-prayer before sunrise
  // advances straight to the secondary morning card, per owner example.
  final inWakingWindow = !now.isBefore(fajrTime) && now.isBefore(morningStart);
  if (inWakingWindow && !fajrDoneBeforeSunrise && !done('waking')) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.waking,
      progressKey: 'waking',
    );
  }

  // 3. Sleep: after the Isha after-prayer window ends, through Fajr.
  final inSleepWindow = now.isBefore(fajrTime) || !now.isBefore(sleepStart);
  if (inSleepWindow && !done('sleep')) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.sleep,
      progressKey: 'sleep',
    );
  }

  // 4. Secondary morning: from Fajr onward when nothing time-specific is
  // waiting (including the Fajr-completed-before-sunrise example).
  final inMorningWindow = !now.isBefore(fajrTime) && now.isBefore(eveningStart);
  if (inMorningWindow && !done('morning')) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.morning,
      progressKey: 'morning',
    );
  }

  // 5. Secondary evening: from 18:00 onward.
  if (!now.isBefore(eveningStart) && !done('evening')) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.evening,
      progressKey: 'evening',
    );
  }

  // Everything applicable is completed (or no window matched): show the
  // natural current slot in its completed look.
  if (now.isBefore(fajrTime)) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.sleep,
      progressKey: 'sleep',
    );
  }
  if (now.isBefore(eveningStart)) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.morning,
      progressKey: 'morning',
    );
  }
  if (!now.isBefore(sleepStart)) {
    return const AdhkarCardSlot(
      state: AdhkarCardState.sleep,
      progressKey: 'sleep',
    );
  }
  return const AdhkarCardSlot(
    state: AdhkarCardState.evening,
    progressKey: 'evening',
  );
}
