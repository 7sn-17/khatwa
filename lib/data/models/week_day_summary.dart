import 'package:khatwa/core/models/day_status.dart';

/// One day of the caller's week in a single group (maps `my_week_summary`).
///
/// The Today screen's week strip reads these seven rows: one per Damascus day,
/// oldest first. It exists because the client cannot join `daily_assignments`
/// into a week (one row per day) and `points_ledger` is private, so the server
/// answers with exactly the caller's own week.
class WeekDaySummary {
  /// Creates a week row.
  const WeekDaySummary({
    required this.day,
    required this.status,
    required this.pagesRead,
    required this.points,
  });

  /// Decodes one `my_week_summary` row.
  factory WeekDaySummary.fromJson(Map<String, Object?> json) => WeekDaySummary(
    day: DateTime.parse(json['day']! as String),
    status: _status(json['status'] as String?),
    pagesRead: (json['pages_read'] as int?) ?? 0,
    points: (json['points'] as int?) ?? 0,
  );

  /// The `Asia/Damascus` day this row describes.
  final DateTime day;

  /// What the caller did that day. [DayStatus.none] means there was no
  /// assignment row at all — before the 06:00 distribution, or before they
  /// joined the group.
  final DayStatus status;

  /// The pages the points ledger counted that day; 0 until the day is scored.
  final int pagesRead;

  /// The points earned that day; 0 until the day is scored.
  final int points;

  /// Encodes the row for the local cache. The keys match [WeekDaySummary
  /// .fromJson], so a cached week decodes exactly like a fresh one.
  Map<String, Object?> toJson() => <String, Object?>{
    'day': _day(day),
    'status': _statusValue,
    'pages_read': pagesRead,
    'points': points,
  };

  String get _statusValue => switch (status) {
    DayStatus.finished => 'completed',
    DayStatus.pending => 'pending',
    DayStatus.missed => 'missed',
    DayStatus.frozen => 'frozen',
    DayStatus.none => 'none',
  };

  /// The date part only: the RPC returns a `date`, so a time component would
  /// make a cached row differ from a fresh one.
  static String _day(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  static DayStatus _status(String? raw) => switch (raw) {
    'completed' => DayStatus.finished,
    'pending' => DayStatus.pending,
    'missed' => DayStatus.missed,
    'frozen' => DayStatus.frozen,
    _ => DayStatus.none,
  };
}
