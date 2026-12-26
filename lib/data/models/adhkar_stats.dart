/// The caller's own morning/evening adhkar consistency (`my_adhkar_stats`).
///
/// Both categories are reported separately and only from completed Damascus
/// days recorded by the server: a streak runs through today when completed, or
/// through yesterday while today is still open; a missed yesterday resets it.
class AdhkarStats {
  /// Creates the stats row.
  const AdhkarStats({
    required this.morningStreak,
    required this.morningDays,
    required this.eveningStreak,
    required this.eveningDays,
  });

  /// Decodes the single `my_adhkar_stats` row.
  factory AdhkarStats.fromJson(Map<String, Object?> json) => AdhkarStats(
    morningStreak: (json['morning_streak'] as num?)?.toInt() ?? 0,
    morningDays: (json['morning_days'] as num?)?.toInt() ?? 0,
    eveningStreak: (json['evening_streak'] as num?)?.toInt() ?? 0,
    eveningDays: (json['evening_days'] as num?)?.toInt() ?? 0,
  );

  /// Zero for a member with no completed adhkar days yet.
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

  /// Whether neither category has a completed day yet.
  bool get isEmpty => morningDays == 0 && eveningDays == 0;
}
