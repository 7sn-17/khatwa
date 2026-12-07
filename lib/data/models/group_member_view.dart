/// A group member as the UI needs them: identity, display name, picture and
/// whether they are the admin. Built by joining `group_members` with
/// `profiles`, so widgets never handle the raw membership row.
class GroupMemberView {
  /// Creates a member view.
  const GroupMemberView({
    required this.userId,
    required this.displayName,
    required this.isAdmin,
    this.avatarUrl,
  });

  /// The member's user id.
  final String userId;

  /// The member's display name.
  final String displayName;

  /// The member's Google picture URL, if any.
  final String? avatarUrl;

  /// Whether this member is the group admin.
  final bool isAdmin;
}
