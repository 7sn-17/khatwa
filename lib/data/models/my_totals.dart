/// The caller's own lifetime totals (maps `my_totals`).
///
/// Both numbers come from the ledger and nobody else's: [points] is the real
/// balance a freeze is bought from (the negative purchases are already in it),
/// and [pagesRead] is what the daily rows recorded — including pages that were
/// owed and earn 1 point per two backlog pages per day, so the figure never
/// flatters or hides a backlog.
class MyTotals {
  /// Creates the totals.
  const MyTotals({required this.points, required this.pagesRead});

  /// Decodes the single `my_totals` row.
  factory MyTotals.fromJson(Map<String, Object?> json) => MyTotals(
    points: (json['points'] as num?)?.toInt() ?? 0,
    pagesRead: (json['pages_read'] as num?)?.toInt() ?? 0,
  );

  /// The lifetime points balance.
  final int points;

  /// Pages read, lifetime.
  final int pagesRead;
}
