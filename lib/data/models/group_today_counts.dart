/// Today's counts for one of the caller's groups (maps `my_groups_today`).
///
/// The Today screen's groups card shows "5/8 أنهوا" on every group tile. One
/// call answers the whole card, so the client never asks for each group's day
/// view in turn (the free-plan rule against prefetching day views).
class GroupTodayCounts {
  /// Creates today's counts for one group.
  const GroupTodayCounts({
    required this.groupId,
    required this.memberCount,
    required this.doneCount,
  });

  /// Decodes one `my_groups_today` row.
  factory GroupTodayCounts.fromJson(Map<String, Object?> json) =>
      GroupTodayCounts(
        groupId: json['group_id']! as String,
        memberCount: (json['member_count'] as int?) ?? 0,
        doneCount: (json['done_count'] as int?) ?? 0,
      );

  /// The group these counts belong to.
  final String groupId;

  /// How many members the group has (banned members excluded).
  final int memberCount;

  /// How many members have finished today's wird.
  final int doneCount;

  /// Whether everybody has finished today.
  bool get allDone => memberCount > 0 && doneCount >= memberCount;

  /// Encodes the counts for the local offline cache.
  Map<String, Object?> toJson() => <String, Object?>{
    'group_id': groupId,
    'member_count': memberCount,
    'done_count': doneCount,
  };
}
