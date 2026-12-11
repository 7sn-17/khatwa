/// A member's role in a group (PRD §6.5).
///
/// This is the server's `group_members.role`, and the reason «تعيين مشرف» is no
/// longer a transfer: a group has exactly one [owner], any number of [admin]s
/// the owner appoints, and [member] for everyone else.
///
/// It lives in `core` because three layers read the same three values: the data
/// layer (the rosters the RPCs return), the UI models, and the screens that
/// decide which actions to offer. The server is still the only thing that
/// enforces them — hiding a button is never the guard.
enum GroupRole {
  /// The group's owner. Exactly one per group: the only role that may promote,
  /// demote, hand the group over, or delete it.
  owner,

  /// A supervisor the owner appointed: the owner's day-to-day powers, with no
  /// say over who leads the group.
  admin,

  /// A plain member.
  member;

  /// Decodes a `role` from the server or the local cache.
  ///
  /// Anything unknown — a value this build predates, or a null in a cache
  /// written before the owner role existed — reads as [member], which grants
  /// nothing.
  static GroupRole parse(Object? raw) => switch (raw) {
    'owner' => GroupRole.owner,
    'admin' => GroupRole.admin,
    _ => GroupRole.member,
  };

  /// Whether this role administers the group (the owner or an admin).
  bool get isAdmin => this != GroupRole.member;

  /// Whether this role owns the group.
  bool get isOwner => this == GroupRole.owner;

  /// The value the server stores and the local cache keeps.
  String get value => name;
}
