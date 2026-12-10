/// One member's place in a group's ranking (maps `group_leaderboard`).
///
/// The server computes the whole thing — place, pages, the three point
/// components and whether it is the caller — in one read, so the app never
/// scores or sorts anything itself. That is deliberate: a ranking the client
/// can compute is a ranking two clients can compute differently.
class LeaderboardRow {
  /// Creates one row.
  const LeaderboardRow({
    required this.userId,
    required this.displayName,
    required this.place,
    required this.pagesRead,
    required this.totalPoints,
    this.avatarUrl,
    this.finishedAt,
    this.finishRank,
    this.bidPages = 0,
    this.isMe = false,
  });

  /// Decodes one `group_leaderboard` row.
  factory LeaderboardRow.fromJson(Map<String, Object?> json) => LeaderboardRow(
    userId: json['user_id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    place: (json['place'] as num?)?.toInt() ?? 0,
    pagesRead: (json['pages_read'] as num?)?.toInt() ?? 0,
    totalPoints: (json['total_points'] as num?)?.toInt() ?? 0,
    finishRank: (json['finish_rank'] as num?)?.toInt(),
    finishedAt: json['finished_at'] == null
        ? null
        : DateTime.parse(json['finished_at']! as String),
    bidPages: (json['bid_pages'] as num?)?.toInt() ?? 0,
    isMe: (json['is_me'] as bool?) ?? false,
  );

  /// The member this row belongs to.
  final String userId;

  /// The member's name at read time.
  final String displayName;

  /// The member's picture, when they have one.
  final String? avatarUrl;

  /// The member's place in the period, 1-based, from the server.
  final int place;

  /// Pages read in the period.
  final int pagesRead;

  /// The period's points — pages + speed + bonus, as the server scored them.
  final int totalPoints;

  /// Who finished first / second / third today, when they did.
  final int? finishRank;

  /// When they finished today's wird, if they did.
  final DateTime? finishedAt;

  /// Extra pages they bid for today.
  final int bidPages;

  /// Whether this row is the caller's own.
  final bool isMe;
}
