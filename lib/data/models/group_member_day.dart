import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/models/group_role.dart';

/// A group member as the group screen needs them today (PRD §8.3): identity,
/// personal streak, whether they finished, plus the group streak and when it
/// last froze.
///
/// Built by the `group_day_view` RPC, so the screen never touches the database.
class GroupMemberDay {
  /// Creates a member day view.
  const GroupMemberDay({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.personalStreak,
    required this.groupStreak,
    required this.status,
    this.avatarUrl,
    this.startPage,
    this.endPage,
    this.groupFrozeOn,
    this.finishedAt,
    this.nudgesToday = 0,
    this.canNudge = true,
    this.streakFrozen = false,
  });

  /// Decodes one `group_day_view` row.
  factory GroupMemberDay.fromJson(Map<String, Object?> json) => GroupMemberDay(
    userId: json['user_id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    role: GroupRole.parse(json['role']),
    personalStreak: (json['personal_streak'] as int?) ?? 0,
    groupStreak: (json['group_streak'] as int?) ?? 0,
    status: _status(json['status'] as String?),
    startPage: json['start_page'] as int?,
    endPage: json['end_page'] as int?,
    groupFrozeOn: json['group_froze_on'] == null
        ? null
        : DateTime.parse(json['group_froze_on']! as String),
    finishedAt: json['finished_at'] as String?,
    nudgesToday: (json['nudges_today'] as int?) ?? 0,
    canNudge: (json['can_nudge'] as bool?) ?? true,
    streakFrozen: json['streak_frozen'] == true,
  );

  /// The member's user id.
  final String userId;

  /// The member's display name.
  final String displayName;

  /// The member's Google picture URL, if any.
  final String? avatarUrl;

  /// This member's role: the server's `group_members.role`, so the «المالك»
  /// and «مشرف» pills mark who leads the group instead of guessing from who
  /// is looking.
  final GroupRole role;

  /// Whether this member owns the group.
  bool get isOwner => role.isOwner;

  /// Whether this member administers the group (the owner or an admin).
  bool get isAdmin => role.isAdmin;

  /// The member's personal streak in days.
  final int personalStreak;

  /// The group's streak in days (the same for every member).
  final int groupStreak;

  /// What this member did today.
  final DayStatus status;

  /// First page of today's wird for this member, if any.
  final int? startPage;

  /// Last page of today's wird for this member, if any.
  final int? endPage;

  /// The last day the group streak froze, if it ever did.
  final DateTime? groupFrozeOn;

  /// When this member finished today's wird, as the server's Damascus clock
  /// rendered it (`HH24:MI`), or null when they have not finished. It is a
  /// string, not a `DateTime`: it is a wall-clock reading the server already
  /// resolved, so the device clock can never move it.
  final String? finishedAt;

  /// How many times the signed-in caller has nudged THIS member today, as the
  /// server counts it (Damascus day). 0 when never. It drives the «شجّعه» /
  /// «شجّعته» state, so the button can never claim an encouragement the server
  /// would refuse — or hide one it would still accept.
  final int nudgesToday;

  /// Whether the recipient is taking encouragement at all (their own
  /// «التشجيعات» switch, read by the server in the same pass). False means the
  /// button is shown as settled-looking but still answers with the sentence
  /// that says why, because that sentence is what the member reads.
  final bool canNudge;

  /// Whether the member's latest settled day was protected by a freeze.
  final bool streakFrozen;

  /// A copy with a changed day status, used when a Realtime event patches the
  /// cached view without a new request (PRD §15.3).
  GroupMemberDay copyWith({DayStatus? status}) => GroupMemberDay(
    userId: userId,
    displayName: displayName,
    avatarUrl: avatarUrl,
    role: role,
    personalStreak: personalStreak,
    groupStreak: groupStreak,
    status: status ?? this.status,
    startPage: startPage,
    endPage: endPage,
    groupFrozeOn: groupFrozeOn,
    finishedAt: finishedAt,
    nudgesToday: nudgesToday,
    canNudge: canNudge,
    streakFrozen: streakFrozen,
  );

  /// Encodes the member for the local cache (PRD §15.4). The keys match
  /// [GroupMemberDay.fromJson], so a cached view decodes like a fresh one.
  Map<String, Object?> toJson() => {
    'user_id': userId,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'role': role.value,
    'personal_streak': personalStreak,
    'group_streak': groupStreak,
    'status': _statusValue,
    'start_page': startPage,
    'end_page': endPage,
    'group_froze_on': groupFrozeOn?.toIso8601String(),
    'finished_at': finishedAt,
    'nudges_today': nudgesToday,
    'can_nudge': canNudge,
    'streak_frozen': streakFrozen,
  };

  String? get _statusValue => switch (status) {
    DayStatus.finished => 'completed',
    DayStatus.pending => 'pending',
    DayStatus.missed => 'missed',
    DayStatus.frozen => 'frozen',
    DayStatus.none => null,
  };

  static DayStatus _status(String? raw) => switch (raw) {
    'completed' => DayStatus.finished,
    'pending' => DayStatus.pending,
    'missed' => DayStatus.missed,
    'frozen' => DayStatus.frozen,
    _ => DayStatus.none,
  };
}
