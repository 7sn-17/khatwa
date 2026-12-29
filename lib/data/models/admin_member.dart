/// One row of the group roster (`group_members_list`).
///
/// The Members tab and the transfer-admin sheet read this: the real role, the
/// real ban state, the join date and the member's personal streak — never the
/// prototype's seeded people.
class AdminMember {
  /// Creates a roster row.
  const AdminMember({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.isBanned,
    required this.personalStreak,
    required this.isMe,
    this.avatarUrl,
    this.joinedAt,
    this.streakFrozen = false,
  });

  /// Decodes one `group_members_list` row.
  factory AdminMember.fromJson(Map<String, Object?> json) => AdminMember(
    userId: json['user_id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    role: (json['role'] as String?) ?? 'member',
    isBanned: (json['is_banned'] as bool?) ?? false,
    joinedAt: json['joined_at'] == null
        ? null
        : DateTime.parse(json['joined_at']! as String),
    personalStreak: (json['personal_streak'] as num?)?.toInt() ?? 0,
    isMe: (json['is_me'] as bool?) ?? false,
    streakFrozen: json['streak_frozen'] == true,
  );

  final String userId;
  final String displayName;
  final String? avatarUrl;
  final String role;
  final bool isBanned;
  final DateTime? joinedAt;
  final int personalStreak;
  final bool streakFrozen;
  final bool isMe;

  /// Whether this member holds the group's admin role.
  /// Whether this member owns the group (exactly one per group).
  bool get isOwner => role == 'owner';

  /// Whether this member administers the group: the owner or an admin.
  bool get isAdmin => role == 'owner' || role == 'admin';
}
