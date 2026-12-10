/// The admin screen's one read (`group_admin_overview`).
///
/// It carries every field the settings draft edits, the real member count,
/// whether the caller really is the group's admin (so member mode is a server
/// fact, not a demo flag), the two tab counts, and the caller's own
/// member-limit request and, once it is answered, the number that was granted
/// and the refusal reason. The lists (members, requests, reports) stay separate
/// reads, loaded when their tab opens.
class AdminOverview {
  /// Creates the overview.
  const AdminOverview({
    required this.id,
    required this.name,
    required this.pagesPerDay,
    required this.currentGroupPage,
    required this.joinPolicy,
    required this.type,
    required this.inviteCode,
    required this.maxMembers,
    required this.remindAfternoon,
    required this.remindEvening,
    required this.encourageOn,
    required this.biddingOn,
    required this.freezeOn,
    required this.rankingOn,
    required this.memberCount,
    required this.isAdmin,
    required this.joinRequests,
    required this.openReports,
    this.limitRequestStatus,
    this.limitRequested,
    this.limitApproved,
    this.limitMessage,
  });

  /// Decodes the single `group_admin_overview` row.
  factory AdminOverview.fromJson(Map<String, Object?> json) => AdminOverview(
    id: json['id']! as String,
    name: (json['name'] as String?) ?? '',
    pagesPerDay: (json['pages_per_day'] as num?)?.toInt() ?? 1,
    currentGroupPage: (json['current_group_page'] as num?)?.toInt() ?? 0,
    joinPolicy: (json['join_policy'] as String?) ?? 'code',
    type: (json['type'] as String?) ?? 'private',
    inviteCode: (json['invite_code'] as String?) ?? '',
    maxMembers: (json['max_members'] as num?)?.toInt() ?? 10,
    remindAfternoon: (json['remind_afternoon'] as bool?) ?? true,
    remindEvening: (json['remind_evening'] as bool?) ?? true,
    encourageOn: (json['encourage_on'] as bool?) ?? true,
    biddingOn: (json['bidding_on'] as bool?) ?? true,
    freezeOn: (json['freeze_on'] as bool?) ?? true,
    rankingOn: (json['ranking_on'] as bool?) ?? true,
    memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
    isAdmin: (json['is_admin'] as bool?) ?? false,
    joinRequests: (json['join_requests'] as num?)?.toInt() ?? 0,
    openReports: (json['open_reports'] as num?)?.toInt() ?? 0,
    limitRequestStatus: json['limit_request_status'] as String?,
    limitRequested: (json['limit_requested'] as num?)?.toInt(),
    limitApproved: (json['limit_approved'] as num?)?.toInt(),
    limitMessage: json['limit_message'] as String?,
  );

  final String id;
  final String name;
  final int pagesPerDay;
  final int currentGroupPage;
  final String joinPolicy;
  final String type;
  final String inviteCode;

  /// The hard member cap the server enforces right now (2–10 self-served, up to
  /// 50 after an app-admin approval).
  final int maxMembers;

  final bool remindAfternoon;
  final bool remindEvening;
  final bool encourageOn;
  final bool biddingOn;
  final bool freezeOn;
  final bool rankingOn;
  final int memberCount;

  /// Whether the caller really administers this group.
  final bool isAdmin;

  /// Pending join requests and open reports — the two tab badges.
  final int joinRequests;
  final int openReports;

  /// The caller's latest member-limit request for this group, if any: its
  /// status, the number asked for, and — once the app admin answered — the
  /// number actually granted and the refusal reason (the reason is what the
  /// group's admins read; members are never told).
  final String? limitRequestStatus;
  final int? limitRequested;
  final int? limitApproved;
  final String? limitMessage;
}
