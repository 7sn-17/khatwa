import 'package:khatwa/data/models/badge_models.dart';

/// One member's public-safe profile, as `member_profile_summary` returns it.
///
/// Plain JSON decoding on purpose, like the app's notification model: the shape
/// is small and fixed by one server function, and a hand-written decoder keeps
/// the contract readable in one place.
///
/// **Nothing here is private.** The server never sends an email, a phone
/// number, a Firebase installation id, an IP or a token — and this class has no
/// field for one either, so it could not carry one by accident. The `penalties`
/// array is the one sensitive part, and the server withholds it entirely (empty
/// and `canViewPenalties: false`) from anyone but the member, an app admin, or
/// the admin of the named group the target belongs to.
class MemberProfileSummary {
  /// Creates a summary.
  const MemberProfileSummary({
    required this.userId,
    required this.displayName,
    required this.isSelf,
    required this.pointsTotal,
    required this.pagesTotal,
    required this.khatmahsDone,
    required this.canNudge,
    required this.canReport,
    required this.week,
    required this.sharedGroups,
    this.readingPage = 0,
    this.rank = 1,
    this.badges = const <EarnedBadgeData>[],
    this.canViewPenalties = false,
    this.penalties = const <MemberPenalty>[],
    this.serverNow,
    this.avatarUrl,
    this.groupId,
    this.inGroup = false,
    this.role,
    this.joinedAt,
    this.personalStreak,
    this.groupStreak,
    this.currentGroup,
    this.streakFrozen = false,
  });

  /// Decodes one `member_profile_summary` row.
  factory MemberProfileSummary.fromJson(Map<String, Object?> json) {
    final capabilities = json['capabilities'];
    final caps = capabilities is Map<String, Object?>
        ? capabilities
        : const <String, Object?>{};
    return MemberProfileSummary(
      userId: json['user_id']! as String,
      displayName: (json['display_name'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
      isSelf: json['is_self'] == true,
      groupId: json['group_id'] as String?,
      inGroup: json['in_group'] == true,
      role: json['role'] as String?,
      joinedAt: switch (json['joined_at']) {
        final String raw => DateTime.tryParse(raw),
        _ => null,
      },
      personalStreak: (json['personal_streak'] as num?)?.toInt(),
      groupStreak: (json['group_streak'] as num?)?.toInt(),
      pointsTotal: (json['points_total'] as num?)?.toInt() ?? 0,
      pagesTotal: (json['pages_total'] as num?)?.toInt() ?? 0,
      readingPage: (json['reading_page'] as num?)?.toInt() ?? 0,
      khatmahsDone: (json['khatmahs_done'] as num?)?.toInt() ?? 0,
      rank: (json['rank'] as num?)?.toInt() ?? 1,
      badges: _badges(json['badges']),
      canNudge: caps['can_nudge'] == true,
      canReport: caps['can_report'] == true,
      canViewPenalties: caps['can_view_penalties'] == true,
      penalties: _penalties(json['penalties']),
      serverNow: DateTime.tryParse('${json['server_now']}'),
      week: _week(json['week']),
      sharedGroups: _shared(json['shared_groups']),
      currentGroup: _oneGroup(json['member_group']),
      streakFrozen: json['streak_frozen'] == true,
    );
  }

  /// The member's id.
  final String userId;

  /// Their display name.
  final String displayName;

  /// Their photo, if they have one.
  final String? avatarUrl;

  /// Whether this is the caller.
  final bool isSelf;

  /// The group asked about, when the caller named one.
  final String? groupId;

  /// Whether the member is in that group.
  final bool inGroup;

  /// Their role in that group (`owner` / `admin` / `member`), or null.
  final String? role;

  /// When they joined that group, or null.
  final DateTime? joinedAt;

  /// Their streak inside that group, or null when no group was named.
  final int? personalStreak;

  /// The group's own streak, or null when no group was named.
  final int? groupStreak;

  /// Whether the member's latest settled day was protected by a freeze.
  final bool streakFrozen;

  /// All-time points.
  final int pointsTotal;

  /// All-time pages read.
  final int pagesTotal;

  /// The member's current personal reading page pointer.
  final int readingPage;

  /// All-time completed khatmahs.
  final int khatmahsDone;

  /// The member's all-time points place (active days, then pages ties).
  final int rank;

  /// Earned badges only; locked/progress live in Statistics.
  final List<EarnedBadgeData> badges;

  /// Whether the caller may encourage this member.
  final bool canNudge;

  /// Whether the caller may report this member.
  final bool canReport;

  /// Whether the caller may see this member's sanctions history.
  final bool canViewPenalties;

  /// The member's sanctions history — empty unless [canViewPenalties].
  final List<MemberPenalty> penalties;

  /// The server's own clock at the moment of the read. A remaining-time
  /// countdown is measured from this, never from the device.
  final DateTime? serverNow;

  /// The member's last seven days in the named group, oldest first.
  final List<MemberWeekDay> week;

  /// The groups the caller and this member share (at most five).
  final List<SharedGroupBrief> sharedGroups;

  /// The active group this member belongs to, only when the caller is an app
  /// admin. Null for every other caller, including the member themselves.
  final SharedGroupBrief? currentGroup;

  static List<MemberWeekDay> _week(Object? value) => <MemberWeekDay>[
    if (value is List)
      for (final row in value)
        if (row is Map<String, Object?>) MemberWeekDay.fromJson(row),
  ];

  static List<EarnedBadgeData> _badges(Object? value) => <EarnedBadgeData>[
    if (value is List)
      for (final row in value)
        if (row is Map<String, Object?>) EarnedBadgeData.fromJson(row),
  ];

  static List<MemberPenalty> _penalties(Object? value) => <MemberPenalty>[
    if (value is List)
      for (final row in value)
        if (row is Map<String, Object?>) MemberPenalty.fromJson(row),
  ];

  static List<SharedGroupBrief> _shared(Object? value) => <SharedGroupBrief>[
    if (value is List)
      for (final row in value)
        if (row is Map<String, Object?>) SharedGroupBrief.fromJson(row),
  ];

  static SharedGroupBrief? _oneGroup(Object? value) =>
      value is Map<String, Object?> ? SharedGroupBrief.fromJson(value) : null;
}

/// One day of the member's week inside the group.
class MemberWeekDay {
  /// Creates a day.
  const MemberWeekDay({required this.day, required this.status});

  /// Decodes one entry.
  factory MemberWeekDay.fromJson(Map<String, Object?> json) => MemberWeekDay(
    day: (json['day'] as String?) ?? '',
    status: (json['status'] as String?) ?? 'none',
  );

  /// The Damascus day, `yyyy-MM-dd`.
  final String day;

  /// `completed` / `frozen` / `pending` / `none`.
  final String status;
}

/// The little a tile needs about a shared group.
class SharedGroupBrief {
  /// Creates a brief.
  const SharedGroupBrief({
    required this.id,
    required this.name,
    required this.memberCount,
    this.cover,
    this.iconName,
    this.pictureUrl,
  });

  /// Decodes one entry.
  factory SharedGroupBrief.fromJson(Map<String, Object?> json) =>
      SharedGroupBrief(
        id: (json['id'] as String?) ?? '',
        name: (json['name'] as String?) ?? '',
        cover: (json['cover'] as num?)?.toInt(),
        iconName: json['icon_name'] as String?,
        pictureUrl: json['picture_url'] as String?,
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
      );

  /// The group id — what selecting it sends back.
  final String id;

  /// The group's name.
  final String name;

  /// The colour family the group chose — an index into `GroupLook.covers` — or
  /// null for a group that never chose, which falls back to an id-derived pair.
  final int? cover;

  /// The glyph the group chose, if any.
  final String? iconName;

  /// The uploaded picture, if any.
  final String? pictureUrl;

  /// How many members it has.
  final int memberCount;
}

/// One row of a member's sanctions history.
///
/// The server sends this only to the member themselves, an app admin, or the
/// admin of the group the member belongs to; a regular member never receives
/// another member's rows at all, so there is nothing here to filter on the
/// client. `expired` is the server's own verdict (`ends_at <= now()`), so an
/// elapsed sanction reads «منتهية» even though the row is still `active`.
class MemberPenalty {
  /// Creates a penalty row.
  const MemberPenalty({
    required this.id,
    required this.scope,
    required this.type,
    required this.reason,
    required this.active,
    required this.expired,
    required this.createdAt,
    this.groupId,
    this.groupName,
    this.endsAt,
    this.liftedAt,
    this.liftReason,
  });

  /// Decodes one history entry.
  factory MemberPenalty.fromJson(Map<String, Object?> json) => MemberPenalty(
    id: (json['id'] as String?) ?? '',
    scope: (json['scope'] as String?) ?? 'group',
    type: (json['type'] as String?) ?? 'warning',
    reason: (json['reason'] as String?) ?? '',
    active: json['active'] == true,
    expired: json['expired'] == true,
    createdAt: DateTime.tryParse('${json['created_at']}') ?? DateTime(1970),
    groupId: json['group_id'] as String?,
    groupName: json['group_name'] as String?,
    endsAt: DateTime.tryParse('${json['ends_at']}'),
    liftedAt: DateTime.tryParse('${json['lifted_at']}'),
    liftReason: json['lift_reason'] as String?,
  );

  /// The row id.
  final String id;

  /// `group` or `app`.
  final String scope;

  /// The sanction type, as the schema names it.
  final String type;

  /// The reason the admin gave — always present.
  final String reason;

  /// Whether the decision is still in force (an elapsed one stays `true`; see
  /// [expired]).
  final bool active;

  /// Whether it has elapsed by itself.
  final bool expired;

  /// When it started.
  final DateTime createdAt;

  /// The group it applies to, or null for an app-wide one.
  final String? groupId;

  /// That group's name.
  final String? groupName;

  /// When it lapses by itself, if it does.
  final DateTime? endsAt;

  /// When it was lifted, if it was.
  final DateTime? liftedAt;

  /// Why it was lifted.
  final String? liftReason;
}
