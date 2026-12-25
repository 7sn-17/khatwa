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
  });

  /// Decodes one row.
  factory PointsSources.fromJson(Map<String, Object?> json) => PointsSources(
    wird: (json['wird'] as num?)?.toInt() ?? 0,
    extra: (json['extra'] as num?)?.toInt() ?? 0,
    adhkar: (json['adhkar'] as num?)?.toInt() ?? 0,
    streak: (json['streak'] as num?)?.toInt() ?? 0,
    rewards: (json['rewards'] as num?)?.toInt() ?? 0,
    total: (json['total'] as num?)?.toInt() ?? 0,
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
}
