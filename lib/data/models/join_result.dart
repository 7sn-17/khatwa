/// The outcome of joining a group by its invite code (PRD §6.3).
///
/// `join_group_by_code` returns jsonb: either the caller is in (a real join),
/// or the group needs moderator approval and a request is now pending. Both are
/// success — only a real refusal throws a `GroupException`.
class JoinByCodeResult {
  /// Creates a result.
  const JoinByCodeResult({required this.pending, this.groupId, this.name});

  /// True when the group needs approval and a request is now pending.
  final bool pending;

  /// The group's id, when known.
  final String? groupId;

  /// The group's name, when known.
  final String? name;
}
