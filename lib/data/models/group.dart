/// Maps a row of the `groups` table (PRD §14.2).
enum GroupType { private, public }

enum GroupStatus { active, finished, deleted }

class Group {
  const Group({
    required this.id,
    required this.name,
    required this.type,
    required this.inviteCode,
    required this.pagesPerDay,
    required this.currentGroupPage,
    required this.adminId,
    required this.status,
  });

  final String id;
  final String name;
  final GroupType type;
  final String inviteCode;
  final int pagesPerDay;

  /// Group-wide page pointer, independent of each member's personal pointer.
  final int currentGroupPage;

  final String adminId;
  final GroupStatus status;

  factory Group.fromMap(Map<String, dynamic> map) => Group(
    id: map['id'] as String,
    name: map['name'] as String,
    type: GroupType.values.byName(map['type'] as String),
    inviteCode: map['invite_code'] as String,
    pagesPerDay: map['pages_per_day'] as int,
    currentGroupPage: (map['current_group_page'] ?? 1) as int,
    adminId: map['admin_id'] as String,
    status: GroupStatus.values.byName((map['status'] ?? 'active') as String),
  );
}
