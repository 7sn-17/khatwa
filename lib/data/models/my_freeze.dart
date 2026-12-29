/// The caller's streak-freeze state, as `my_freeze` reports it.
///
/// Freezes are earned by actual commitment days (7, 14, 21, 28, then ×1.5)
/// and used automatically on an absence. The server owns every number; the
/// app only renders this row.
class MyFreeze {
  /// Creates the freeze state.
  const MyFreeze({
    required this.available,
    required this.earnedTotal,
    required this.cycleEarned,
    required this.commitmentDays,
    required this.streakFrozen,
    required this.nextFreezeNumber,
    required this.nextRequiredDays,
    required this.nextRemainingDays,
    required this.previousRequiredDays,
  });

  /// Decodes the single `my_freeze` row.
  factory MyFreeze.fromJson(Map<String, Object?> json) => MyFreeze(
    available: (json['freezes_available'] as num?)?.toInt() ?? 0,
    earnedTotal: (json['freezes_earned_total'] as num?)?.toInt() ?? 0,
    cycleEarned: (json['freezes_cycle_earned'] as num?)?.toInt() ?? 0,
    commitmentDays: (json['commitment_days'] as num?)?.toInt() ?? 0,
    streakFrozen: json['streak_frozen'] == true,
    nextFreezeNumber: (json['next_freeze_number'] as num?)?.toInt() ?? 1,
    nextRequiredDays: (json['next_required_days'] as num?)?.toInt() ?? 7,
    nextRemainingDays: (json['next_remaining_days'] as num?)?.toInt() ?? 7,
    previousRequiredDays:
        (json['previous_required_days'] as num?)?.toInt() ?? 0,
  );

  /// Unused freezes in the stock.
  final int available;

  /// Total freezes earned since the account began.
  final int earnedTotal;

  /// Freezes earned in the current streak cycle (sets next difficulty).
  final int cycleEarned;

  /// Completed days in the current streak cycle.
  final int commitmentDays;

  /// Whether the latest settled day was protected by a freeze.
  final bool streakFrozen;

  /// The number of the next freeze to earn (1-based).
  final int nextFreezeNumber;

  /// Cumulative commitment days required for the next freeze.
  final int nextRequiredDays;

  /// Days remaining until the next freeze.
  final int nextRemainingDays;

  /// Cumulative commitment days of the previous earned freeze.
  final int previousRequiredDays;

  /// The fraction of the current step toward the next freeze (0..1).
  double get progressFraction {
    final span = nextRequiredDays - previousRequiredDays;
    if (span <= 0) return 0;
    final within = commitmentDays - previousRequiredDays;
    return (within / span).clamp(0.0, 1.0);
  }
}
