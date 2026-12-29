/// The five classifications of the new ranking tab, in display order.
enum RankingClassification {
  /// Counted pages read (wird + extra, capped 60/day).
  pages('pages'),

  /// Points earned.
  points('points'),

  /// Completed khatmahs.
  khatmahs('khatmahs'),

  /// Current personal streak.
  streak('streak'),

  /// Confirmed invitations.
  invitations('invitations');

  RankingClassification(this.wire);

  /// The server wire value.
  final String wire;
}

/// The fixed seasons of the ranking tab.
enum RankingPeriod {
  /// Saturday → Friday (Asia/Damascus).
  weekly('weekly'),

  /// Calendar month.
  monthly('monthly'),

  /// Lifetime.
  allTime('all_time');

  RankingPeriod(this.wire);

  /// The server wire value.
  final String wire;
}

/// One row of `get_ranking_board`.
class RankingBoardRow {
  /// Creates a board row.
  const RankingBoardRow({
    required this.userId,
    required this.displayName,
    required this.place,
    required this.value,
    required this.movement,
    required this.activeDays,
    required this.pages,
    this.avatarUrl,
    this.isMe = false,
    this.streakFrozen = false,
  });

  /// Decodes one server row.
  factory RankingBoardRow.fromJson(Map<String, Object?> json) =>
      RankingBoardRow(
        userId: json['user_id']! as String,
        displayName: (json['display_name'] as String?) ?? '',
        avatarUrl: json['avatar_url'] as String?,
        place: (json['place'] as num?)?.toInt() ?? 0,
        value: (json['value'] as num?)?.toInt() ?? 0,
        movement: (json['movement'] as num?)?.toInt() ?? 0,
        activeDays: (json['active_days'] as num?)?.toInt() ?? 0,
        pages: (json['pages'] as num?)?.toInt() ?? 0,
        isMe: json['is_me'] == true,
        streakFrozen: json['streak_frozen'] == true,
      );

  /// Member id.
  final String userId;

  /// Display name.
  final String displayName;

  /// Stored avatar URL.
  final String? avatarUrl;

  /// Server-computed shared place (rank(), not row_number()).
  final int place;

  /// Metric value in the active classification.
  final int value;

  /// Places moved since yesterday: positive = up.
  final int movement;

  /// Active days tie-break value.
  final int activeDays;

  /// Counted pages tie-break value.
  final int pages;

  /// Whether this row is the caller.
  final bool isMe;

  /// Whether the member's latest settled day was protected by a freeze.
  final bool streakFrozen;
}

/// The caller's own position on the active board (`my_ranking_position`).
class RankingPosition {
  /// Creates a position.
  const RankingPosition({
    required this.place,
    required this.value,
    required this.participants,
    required this.activeDays,
    required this.pages,
  });

  /// Decodes one row.
  factory RankingPosition.fromJson(Map<String, Object?> json) =>
      RankingPosition(
        place: (json['place'] as num?)?.toInt() ?? 0,
        value: (json['value'] as num?)?.toInt() ?? 0,
        participants: (json['participants'] as num?)?.toInt() ?? 0,
        activeDays: (json['active_days'] as num?)?.toInt() ?? 0,
        pages: (json['pages'] as num?)?.toInt() ?? 0,
      );

  /// The caller's place.
  final int place;

  /// The caller's metric value.
  final int value;

  /// How many members have a non-zero value on the board.
  final int participants;

  /// Active days tie-break.
  final int activeDays;

  /// Pages tie-break.
  final int pages;
}

/// The countdown facts for the active fixed season (`ranking_season_clock`).
class RankingClock {
  /// Creates the clock.
  const RankingClock({
    required this.serverNow,
    required this.daysLeft,
    this.seasonStart,
    this.seasonEnd,
    this.seasonEndAt,
  });

  /// Decodes one row.
  factory RankingClock.fromJson(Map<String, Object?> json) => RankingClock(
    serverNow: DateTime.tryParse('${json['server_now']}') ?? DateTime.now(),
    seasonStart: DateTime.tryParse('${json['season_start']}'),
    seasonEnd: DateTime.tryParse('${json['season_end']}'),
    seasonEndAt: DateTime.tryParse('${json['season_end_at']}'),
    daysLeft: (json['days_left'] as num?)?.toInt() ?? 0,
  );

  /// The server's own clock at the read.
  final DateTime serverNow;

  /// Fixed season start day (null for all-time).
  final DateTime? seasonStart;

  /// Fixed season end day inclusive (null for all-time).
  final DateTime? seasonEnd;

  /// The instant the season closes (next Damascus midnight after seasonEnd).
  final DateTime? seasonEndAt;

  /// Days left after today; 0 means today is the last day.
  final int daysLeft;
}

/// Everything the ranking screen needs from one server round.
class RankingBoardSnapshot {
  /// Creates a snapshot.
  const RankingBoardSnapshot({
    required this.rows,
    required this.position,
    required this.clock,
  });

  /// Rows ordered by place.
  final List<RankingBoardRow> rows;

  /// The caller's own place, even when they are outside the loaded rows.
  final RankingPosition? position;

  /// The season's clock for the countdown.
  final RankingClock? clock;
}
