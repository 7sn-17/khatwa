/// One earned badge row from the server (profile and badge reads).
class EarnedBadgeData {
  /// Creates an earned badge.
  const EarnedBadgeData({
    required this.badgeId,
    required this.count,
    this.current = false,
  });

  /// Decodes one earned badge.
  factory EarnedBadgeData.fromJson(Map<String, Object?> json) =>
      EarnedBadgeData(
        badgeId: (json['badge_id'] as String?) ?? '',
        count: (json['count'] as num?)?.toInt() ?? 1,
        current: json['current'] == true,
      );

  /// The badge id (matches `KhatwaBadges`).
  final String badgeId;

  /// How many times a repeatable badge was earned.
  final int count;

  /// Whether this is the currently held `khatwa_leader` badge.
  final bool current;
}

/// One row of `my_badge_stats`: all 16 badges, locked or earned.
class BadgeProgressData {
  /// Creates a badge progress row.
  const BadgeProgressData({
    required this.badgeId,
    required this.earned,
    required this.count,
    required this.current,
    required this.progress,
    this.target,
  });

  /// Decodes one row.
  factory BadgeProgressData.fromJson(Map<String, Object?> json) =>
      BadgeProgressData(
        badgeId: (json['badge_id'] as String?) ?? '',
        earned: json['earned'] == true,
        count: (json['count'] as num?)?.toInt() ?? 0,
        current: json['current'] == true,
        progress: (json['progress'] as num?)?.toInt() ?? 0,
        target: (json['target'] as num?)?.toInt(),
      );

  /// The badge id.
  final String badgeId;

  /// Whether the member has earned it.
  final bool earned;

  /// Repeatable badge counter.
  final int count;

  /// Whether this is the current all-time leader badge.
  final bool current;

  /// Progress towards the badge threshold, for progressable badges.
  final int progress;

  /// The threshold, or null for season/leader badges.
  final int? target;
}

/// One pending badge celebration from the server queue.
class BadgeCelebrationData {
  /// Creates a pending celebration.
  const BadgeCelebrationData({
    required this.id,
    required this.badgeId,
    required this.reason,
    required this.earnedAt,
  });

  /// Decodes one row.
  factory BadgeCelebrationData.fromJson(Map<String, Object?> json) =>
      BadgeCelebrationData(
        id: (json['id'] as num?)?.toInt() ?? 0,
        badgeId: (json['badge_id'] as String?) ?? '',
        reason: (json['reason'] as String?) ?? '',
        earnedAt: DateTime.tryParse('${json['earned_at']}') ?? DateTime.now(),
      );

  /// Server queue id.
  final int id;

  /// The badge id.
  final String badgeId;

  /// One-line reason from the server.
  final String reason;

  /// When it was earned.
  final DateTime earnedAt;
}

/// The five sources of a member's points (`my_points_sources` all-time and
/// `my_points_sources_today` for the current Damascus day).
class PointsSources {
  /// Creates the breakdown.
  const PointsSources({
    required this.wird,
    required this.extra,
    required this.adhkar,
    required this.streak,
    required this.rewards,
    required this.total,
    this.morning = 0,
    this.evening = 0,
    this.sleep = 0,
    this.afterPrayer = 0,
    this.waking = 0,
    this.adhkarOther = 0,
    this.weekly = 0,
    this.invitations = 0,
    this.adjustments = 0,
    this.losses = 0,
    this.backlog = 0,
    this.legacy = 0,
  });

  /// Decodes one row.
  factory PointsSources.fromJson(Map<String, Object?> json) => PointsSources(
    wird: (json['wird'] as num?)?.toInt() ?? 0,
    extra: (json['extra'] as num?)?.toInt() ?? 0,
    adhkar: (json['adhkar'] as num?)?.toInt() ?? 0,
    streak: (json['streak'] as num?)?.toInt() ?? 0,
    rewards: (json['rewards'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
    morning: (json['morning'] as num?)?.toInt() ?? 0,
    evening: (json['evening'] as num?)?.toInt() ?? 0,
    sleep: (json['sleep'] as num?)?.toInt() ?? 0,
    afterPrayer: (json['after_prayer'] as num?)?.toInt() ?? 0,
    waking: (json['waking'] as num?)?.toInt() ?? 0,
    adhkarOther: (json['adhkar_other'] as num?)?.toInt() ?? 0,
    weekly: (json['weekly'] as num?)?.toInt() ?? 0,
    invitations: (json['invitations'] as num?)?.toInt() ?? 0,
    adjustments: (json['adjustments'] as num?)?.toInt() ?? 0,
    losses: (json['losses'] as num?)?.toInt() ?? 0,
    backlog: (json['backlog'] as num?)?.toInt() ?? 0,
    legacy: (json['legacy'] as num?)?.toInt() ?? 0,
  );

  /// Points from the daily wird.
  final int wird;

  /// Points from extra reading (mazayada).
  final int extra;

  /// Points from adhkar.
  final int adhkar;

  /// Points from the daily streak.
  final int streak;

  /// Weekly, khatmah and invitation rewards.
  final int rewards;

  /// The total, as the server's own sum.
  final int total;

  /// Adhkar groups by name (points earned by each).
  final int morning;
  final int evening;
  final int sleep;
  final int afterPrayer;
  final int waking;
  final int adhkarOther;

  /// Weekly/khatmah rewards, invitations, positive admin adjustments and
  /// losses (negative; absence/freeze deductions and negative adjustments).
  final int weekly;
  final int invitations;
  final int adjustments;
  final int losses;
  final int backlog;

  /// Any historical points not represented by a newer component column
  /// (displayed as its own row when non-zero, so the rows always sum exactly).
  final int legacy;
}

/// One reward row from `my_points_reward_details`.
class PointsRewardDetail {
  /// Creates a reward detail row.
  const PointsRewardDetail({
    required this.id,
    required this.kind,
    required this.reason,
    required this.points,
    this.earnedOn,
  });

  /// Decodes one row.
  factory PointsRewardDetail.fromJson(Map<String, Object?> json) =>
      PointsRewardDetail(
        id: (json['id'] as String?) ?? '',
        kind: (json['kind'] as String?) ?? 'achievement',
        reason: (json['reason'] as String?) ?? '',
        points: (json['points'] as num?)?.toInt() ?? 0,
        earnedOn: DateTime.tryParse('${json['earned_on']}'),
      );

  /// Stable server row id (`weekly:...`, `khatmah:...`, `legacy:...`).
  final String id;

  /// `achievement` or `encouragement`.
  final String kind;

  /// `full_week`, `khatmah`, or `legacy_speed`.
  final String reason;

  /// Points earned by this reward (positive).
  final int points;

  /// The Damascus day it was credited.
  final DateTime? earnedOn;
}

/// One deduction row from `my_points_deduction_details`.
class PointsDeductionDetail {
  /// Creates a deduction detail row.
  const PointsDeductionDetail({
    required this.id,
    required this.kind,
    required this.reason,
    required this.points,
    this.day,
    this.createdAt,
  });

  /// Decodes one row.
  factory PointsDeductionDetail.fromJson(Map<String, Object?> json) =>
      PointsDeductionDetail(
        id: (json['id'] as num?)?.toInt() ?? 0,
        kind: (json['kind'] as String?) ?? 'adjustment',
        reason: (json['reason'] as String?) ?? '',
        points: (json['points'] as num?)?.toInt() ?? 0,
        day: DateTime.tryParse('${json['day']}'),
        createdAt: DateTime.tryParse('${json['created_at']}'),
      );

  /// `member_adjustments.id`.
  final int id;

  /// `absence`, `freeze`, or `adjustment`.
  final String kind;

  /// Server reason (raw admin reason for adjustments, or `absence_penalty`).
  final String reason;

  /// Negative points value (matches `losses`).
  final int points;

  /// The Damascus day the deduction belongs to.
  final DateTime? day;

  /// When the adjustment row was written.
  final DateTime? createdAt;
}
