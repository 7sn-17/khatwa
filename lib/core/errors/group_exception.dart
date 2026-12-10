/// User-facing group errors, mapped from the Postgres messages raised by the
/// group RPCs (see `supabase/migrations/*_phase_1_2_groups.sql`).
///
/// Lives in `core` so the data layer can throw it and the UI can map it to a
/// localized message, without the UI importing anything from `data`.
enum GroupError {
  /// The invite code is unknown, malformed, or no longer valid.
  invalidCode,

  /// The group already has the maximum of 10 members.
  groupFull,

  /// The user already belongs to the maximum of 5 groups as a member.
  tooManyGroups,

  /// The user already administers the maximum of 3 groups.
  tooManyAdminGroups,

  /// The action requires the group admin.
  notAdmin,

  /// The user is not a member of the group.
  notMember,

  /// The group name is empty or too long.
  invalidName,

  /// The number of pages per day is out of range.
  invalidPages,

  /// The account (or IP) is blocked by the app admin.
  accountBlocked,

  /// The user was banned from this group by its admin.
  banned,

  /// Too many wrong invite codes in an hour; the user must wait.
  tooManyAttempts,

  /// Anything else.
  unknown,
}

/// Thrown by the group repository; the UI maps [error] to a message.
class GroupException implements Exception {
  /// Creates a [GroupException] for [error].
  const GroupException(this.error);

  /// The mapped error.
  final GroupError error;

  @override
  String toString() => 'GroupException(${error.name})';
}
