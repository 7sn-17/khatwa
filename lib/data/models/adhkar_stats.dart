/// The caller's own adhkar consistency for every dhikr category except du'a.
///
/// Categories: morning, evening, sleep, after_prayer and waking. Only fully
/// completed category days recorded by the server count: a streak runs through
/// today when completed, or through yesterday while today is still open; a
/// missed yesterday resets it to zero. Duas are deliberately excluded.
class AdhkarStats {
  /// Creates the stats row.
  const AdhkarStats({
    required this.morningStreak,
    required this.morningDays,
    required this.eveningStreak,
    required this.eveningDays,
    this.sleepStreak = 0,
    this.sleepDays = 0,
    this.afterPrayerStreak = 0,
    this.afterPrayerDays = 0,
    this.wakingStreak = 0,
    this.wakingDays = 0,
    this.morningToday = false,
    this.eveningToday = false,
    this.sleepToday = false,
    this.afterPrayerToday = false,
    this.wakingToday = false,
    this.afterPrayerFajrToday = false,
    this.afterPrayerDhuhrToday = false,
    this.afterPrayerAsrToday = false,
    this.afterPrayerMaghribToday = false,
    this.afterPrayerIshaToday = false,
  });

  /// Decodes the single `my_adhkar_stats` row.
  factory AdhkarStats.fromJson(Map<String, Object?> json) => AdhkarStats(
    morningStreak: (json['morning_streak'] as num?)?.toInt() ?? 0,
    morningDays: (json['morning_days'] as num?)?.toInt() ?? 0,
    eveningStreak: (json['evening_streak'] as num?)?.toInt() ?? 0,
    eveningDays: (json['evening_days'] as num?)?.toInt() ?? 0,
    sleepStreak: (json['sleep_streak'] as num?)?.toInt() ?? 0,
    sleepDays: (json['sleep_days'] as num?)?.toInt() ?? 0,
    afterPrayerStreak: (json['after_prayer_streak'] as num?)?.toInt() ?? 0,
    afterPrayerDays: (json['after_prayer_days'] as num?)?.toInt() ?? 0,
    wakingStreak: (json['waking_streak'] as num?)?.toInt() ?? 0,
    wakingDays: (json['waking_days'] as num?)?.toInt() ?? 0,
    morningToday: (json['morning_today'] as bool?) ?? false,
    eveningToday: (json['evening_today'] as bool?) ?? false,
    sleepToday: (json['sleep_today'] as bool?) ?? false,
    afterPrayerToday: (json['after_prayer_today'] as bool?) ?? false,
    wakingToday: (json['waking_today'] as bool?) ?? false,
    afterPrayerFajrToday: (json['after_prayer_fajr_today'] as bool?) ?? false,
    afterPrayerDhuhrToday: (json['after_prayer_dhuhr_today'] as bool?) ?? false,
    afterPrayerAsrToday: (json['after_prayer_asr_today'] as bool?) ?? false,
    afterPrayerMaghribToday:
        (json['after_prayer_maghrib_today'] as bool?) ?? false,
    afterPrayerIshaToday: (json['after_prayer_isha_today'] as bool?) ?? false,
  );

  /// Zero for a member with no completed dhikr days yet.
  static const AdhkarStats empty = AdhkarStats(
    morningStreak: 0,
    morningDays: 0,
    eveningStreak: 0,
    eveningDays: 0,
  );

  /// Current consecutive completed morning-adhkar days.
  final int morningStreak;

  /// Total completed morning-adhkar days.
  final int morningDays;

  /// Current consecutive completed evening-adhkar days.
  final int eveningStreak;

  /// Total completed evening-adhkar days.
  final int eveningDays;

  /// Current consecutive completed sleep-adhkar days.
  final int sleepStreak;

  /// Total completed sleep-adhkar days.
  final int sleepDays;

  /// Current consecutive completed after-prayer-adhkar days.
  final int afterPrayerStreak;

  /// Total completed after-prayer-adhkar days.
  final int afterPrayerDays;

  /// Current consecutive completed waking-adhkar days.
  final int wakingStreak;

  /// Total completed waking-adhkar days.
  final int wakingDays;

  /// Whether each category is complete on the server's current Damascus day.
  final bool morningToday;
  final bool eveningToday;
  final bool sleepToday;
  final bool afterPrayerToday;
  final bool wakingToday;
  final bool afterPrayerFajrToday;
  final bool afterPrayerDhuhrToday;
  final bool afterPrayerAsrToday;
  final bool afterPrayerMaghribToday;
  final bool afterPrayerIshaToday;

  /// Whether no category has a completed day yet.
  bool get isEmpty =>
      morningDays == 0 &&
      eveningDays == 0 &&
      sleepDays == 0 &&
      afterPrayerDays == 0 &&
      wakingDays == 0;
}
