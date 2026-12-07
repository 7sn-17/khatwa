import 'package:freezed_annotation/freezed_annotation.dart';

part 'daily_assignment.freezed.dart';
part 'daily_assignment.g.dart';

/// State of one member's assignment for a day (maps `daily_assignments`,
/// PRD §14.4).
enum AssignmentStatus { pending, completed, missed, frozen }

/// One member's daily wird: the pages required from them on a date, plus
/// whether they finished (maps `daily_assignments`, PRD §14.4).
@freezed
abstract class DailyAssignment with _$DailyAssignment {
  /// Creates a daily assignment.
  const factory DailyAssignment({
    required String id,
    required String groupId,
    required String userId,
    required DateTime assignmentDate,
    required int startPage,
    required int endPage,
    required AssignmentStatus status,
    DateTime? completedAt,
  }) = _DailyAssignment;

  /// Decodes a `daily_assignments` row.
  factory DailyAssignment.fromJson(Map<String, Object?> json) =>
      _$DailyAssignmentFromJson(json);
}
