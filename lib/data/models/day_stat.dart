import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:khatwa/core/models/day_status.dart';

part 'day_stat.freezed.dart';
part 'day_stat.g.dart';

/// One day of the caller's own history, across every group (maps `my_stats`).
///
/// The statistics screen reads a run of these — one per Damascus day, oldest
/// first — to draw its consistency heatmap and its pages chart. It exists
/// because the client cannot join `daily_assignments` into a run of days (one
/// row per day per group) and `points_ledger` is private, so the server
/// answers with exactly the caller's own days.
///
/// The day is the server's `Asia/Damascus` day, never the phone's clock.
@freezed
abstract class DayStat with _$DayStat {
  /// Creates one day of statistics.
  const factory DayStat({
    /// The `Asia/Damascus` day this row describes.
    required DateTime day,

    /// What the caller did that day. `DayStatus.none` means there was no
    /// assignment row at all — before the 06:00 distribution, or before they
    /// joined any group.
    @JsonKey(fromJson: _dayStatusFromJson, toJson: _dayStatusToJson)
    required DayStatus status,

    /// The pages the points ledger counted that day; 0 until the day is
    /// scored.
    @Default(0) int pagesRead,

    /// The points earned that day; 0 until the day is scored.
    @Default(0) int points,

    /// Whether a freeze protected the caller that day: it earns nothing and
    /// breaks nothing.
    @Default(false) bool froze,

    /// The wird's own page points that day (1 a page, capped at 20). A part of
    /// [points], never a total of its own.
    @Default(0) int wirdPoints,

    /// The day's speed bonus: finished before 12:00 Damascus, and the day's
    /// first three finishers.
    @Default(0) int speedPoints,

    /// The mazayada's own points that day (1 a page, no cap).
    @Default(0) int bidPoints,

    /// The flat 10 for finishing the day's wird.
    @Default(0) int bonusPoints,
  }) = _DayStat;

  /// Decodes one `my_stats` row.
  factory DayStat.fromJson(Map<String, Object?> json) =>
      _$DayStatFromJson(json);
}

/// Decodes the `my_stats.status` string into a day status, falling back to
/// `DayStatus.none` for a day with no assignment or an unknown word.
DayStatus _dayStatusFromJson(Object? raw) => switch (raw) {
  'completed' => DayStatus.finished,
  'pending' => DayStatus.pending,
  'missed' => DayStatus.missed,
  'frozen' => DayStatus.frozen,
  _ => DayStatus.none,
};

/// Encodes a day status back to the word the server uses.
Object? _dayStatusToJson(DayStatus status) => switch (status) {
  DayStatus.finished => 'completed',
  DayStatus.pending => 'pending',
  DayStatus.missed => 'missed',
  DayStatus.frozen => 'frozen',
  DayStatus.none => 'none',
};
