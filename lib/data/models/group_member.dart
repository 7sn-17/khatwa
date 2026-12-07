/// Maps a row of the `group_members` table (PRD §14.3).
enum GroupRole { admin, member }

class GroupMember {
  const GroupMember({
    required this.groupId,
    required this.userId,
    required this.role,
    required this.personalPagePointer,
    required this.personalStreak,
    this.isBanned = false,
  });

  final String groupId;
  final String userId;
  final GroupRole role;

  /// The last page THIS user read. Independent of the group pointer (PRD §10.2).
  final int personalPagePointer;

  final int personalStreak;
  final bool isBanned;

  factory GroupMember.fromMap(Map<String, dynamic> map) => GroupMember(
    groupId: map['group_id'] as String,
    userId: map['user_id'] as String,
    role: GroupRole.values.byName((map['role'] ?? 'member') as String),
    personalPagePointer: (map['personal_page_pointer'] ?? 0) as int,
    personalStreak: (map['personal_streak'] ?? 0) as int,
    isBanned: (map['is_banned'] ?? false) as bool,
  );
}
