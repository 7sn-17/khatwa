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
    // The pointer the wird was issued from — the server's **own memory** of
    // where this day's reading began. It is what `undo_wird` restores, so a
    // member never loses pages read beyond the wird and never re-reads an
    // earlier day's pages (owner's report, 2026-12-15). Null on a row the
    // server did not send it for (an older assignment).
    int? startPointer,
    // Today's due portion (the group's next pages), added in Phase 6b:
    // `due_start_page`..`due_end_page`. The assignment itself may start before
    // it (backlog still owed) or end after it (a member who read ahead), which
    // is how the Today card tells the honest label without recounting pages.
    // Null on a row the server did not send a due range for.
    int? dueStartPage,
    int? dueEndPage,
    // The reader's current page for today's pending assignment: set by the
    // server on every live page shown and moves both ways (backward navigation
    // included). Null before any live page was recorded; the card then starts
    // at start_page without treating it as already-read.
    int? currentPage,
  }) = _DailyAssignment;

  /// Decodes a `daily_assignments` row.
  factory DailyAssignment.fromJson(Map<String, Object?> json) =>
      _$DailyAssignmentFromJson(json);
}
