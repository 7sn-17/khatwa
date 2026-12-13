/// One row of the app-wide ranking (maps `get_global_leaderboard`).
///
/// Unlike a group row this carries no day status and no streak: the member may
/// not be in any group the caller belongs to, so all the app knows — and all it
/// shows — is the public scoreboard (`الترتيب` name, points, pages, place).
class GlobalRankRow {
  /// Creates one row.
  const GlobalRankRow({
    required this.userId,
    required this.displayName,
    required this.place,
    required this.points,
    required this.pages,
    required this.khatmahs,
    required this.streak,
    required this.invitations,
    this.avatarUrl,
    this.isMe = false,
  });

  /// Decodes one `get_global_leaderboard` row.
  factory GlobalRankRow.fromJson(Map<String, Object?> json) => GlobalRankRow(
    userId: json['user_id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    place: (json['place'] as num?)?.toInt() ?? 0,
    points: (json['points'] as num?)?.toInt() ?? 0,
    pages: (json['pages'] as num?)?.toInt() ?? 0,
    khatmahs: (json['khatmahs'] as num?)?.toInt() ?? 0,
    streak: (json['streak'] as num?)?.toInt() ?? 0,
    invitations: (json['invitations'] as num?)?.toInt() ?? 0,
    isMe: (json['is_me'] as bool?) ?? false,
  );

  /// The member's id.
  final String userId;

  /// Their display name.
  final String displayName;

  /// Their avatar, when they have one.
  final String? avatarUrl;

  /// Their true place across the whole app (not just this page).
  final int place;

  /// Points in the chosen period, across every group.
  final int points;

  /// Pages read in the chosen period, across every group.
  final int pages;

  /// Khatmahs this member finished as part of a group, all-time.
  final int khatmahs;

  /// Their best current personal streak, across their groups.
  final int streak;

  /// Invitations that turned into readers (confirmed referrals).
  final int invitations;

  /// Whether this row is the caller.
  final bool isMe;
}

/// The caller's own line on the app-wide ranking (`my_global_rank`).
///
/// Read only when they are not on the page they are looking at, so the
/// «ترتيبك» card never has to claim a place it did not receive.
class MyGlobalRank {
  /// Creates the caller's line.
  const MyGlobalRank({
    required this.place,
    required this.points,
    required this.pages,
    required this.participants,
    required this.khatmahs,
    required this.streak,
    required this.invitations,
  });

  /// Decodes one `my_global_rank` row.
  factory MyGlobalRank.fromJson(Map<String, Object?> json) => MyGlobalRank(
    place: (json['place'] as num?)?.toInt() ?? 0,
    points: (json['points'] as num?)?.toInt() ?? 0,
    pages: (json['pages'] as num?)?.toInt() ?? 0,
    participants: (json['participants'] as num?)?.toInt() ?? 0,
    khatmahs: (json['khatmahs'] as num?)?.toInt() ?? 0,
    streak: (json['streak'] as num?)?.toInt() ?? 0,
    invitations: (json['invitations'] as num?)?.toInt() ?? 0,
  );

  /// The caller's place (1 = top).
  final int place;

  /// Their points in the chosen period.
  final int points;

  /// Their pages in the chosen period.
  final int pages;

  /// How many members scored anything in the period.
  final int participants;

  /// Their all-time khatmah count.
  final int khatmahs;

  /// Their best current personal streak, across their groups.
  final int streak;

  /// Invitations that turned into readers (confirmed referrals) — what the
  /// invitations board ranks.
  final int invitations;
}
