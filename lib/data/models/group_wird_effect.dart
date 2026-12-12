/// What `group_wird_effect` says about a group's wird right now.
///
/// The screen needs one fact it cannot derive: after the admin changed the
/// pages or the start page, did **today** still have an open assignment (so the
/// change is already live), or was the day settled (so it applies from
/// tomorrow)? Only the server knows, because the answer is about every member's
/// today row, not the admin's.
class GroupWirdEffect {
  /// Creates one answer.
  const GroupWirdEffect({
    required this.pagesPerDay,
    required this.startPage,
    required this.pendingToday,
    required this.todayRows,
    required this.appliedToday,
  });

  /// Decodes the RPC's `jsonb` answer.
  factory GroupWirdEffect.fromJson(Map<String, dynamic> json) =>
      GroupWirdEffect(
        pagesPerDay: (json['pages_per_day'] as num?)?.toInt() ?? 0,
        startPage: (json['start_page'] as num?)?.toInt() ?? 0,
        pendingToday: (json['pending_today'] as num?)?.toInt() ?? 0,
        todayRows: (json['today_rows'] as num?)?.toInt() ?? 0,
        appliedToday: json['applied_today'] == true,
      );

  /// The group's daily page count as the server stored it.
  final int pagesPerDay;

  /// The page the next wird starts from (1..604).
  final int startPage;

  /// Today's rows that are still open.
  final int pendingToday;

  /// Every row written for today, settled or not — 0 means the day was never
  /// distributed, so nothing was there to change.
  final int todayRows;

  /// Whether at least one of today's rows was still open and therefore
  /// recomputed by the save.
  final bool appliedToday;
}
