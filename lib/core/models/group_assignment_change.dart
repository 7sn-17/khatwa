import 'package:khatwa/core/models/day_status.dart';

/// One group assignment that changed on the server, as pushed by Supabase
/// Realtime (PRD §15.3).
///
/// Lives in `core` so the screens and the logic layer share it without either
/// one importing Supabase.
class GroupAssignmentChange {
  /// Creates a change event.
  const GroupAssignmentChange({
    required this.userId,
    required this.status,
    this.startPage,
    this.endPage,
  });

  /// Whose assignment changed.
  final String userId;

  /// The new state of that member's day.
  final DayStatus status;

  /// First page of their wird, when the row carries it.
  final int? startPage;

  /// Last page of their wird, when the row carries it.
  final int? endPage;
}
