/// One pending join request (`group_join_requests`).
class JoinRequestEntry {
  /// Creates a join request row.
  const JoinRequestEntry({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.minutesAgo,
    required this.dayOffset,
    required this.memberOf,
    required this.atGroupLimit,
    this.avatarUrl,
    this.requestedAt,
  });

  /// Decodes one `group_join_requests` row.
  factory JoinRequestEntry.fromJson(Map<String, Object?> json) =>
      JoinRequestEntry(
        id: json['id']! as String,
        userId: json['user_id']! as String,
        displayName: (json['display_name'] as String?) ?? '',
        avatarUrl: json['avatar_url'] as String?,
        requestedAt: json['requested_at'] == null
            ? null
            : DateTime.parse(json['requested_at']! as String),
        minutesAgo: (json['minutes_ago'] as num?)?.toInt() ?? 0,
        dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
        memberOf: (json['member_of'] as num?)?.toInt() ?? 0,
        atGroupLimit: (json['at_group_limit'] as bool?) ?? false,
      );

  final String id;
  final String userId;
  final String displayName;
  final String? avatarUrl;
  final DateTime? requestedAt;

  /// How long ago it arrived, against the server's Damascus clock.
  final int minutesAgo;

  /// 0 = today in Damascus, 1 = yesterday.
  final int dayOffset;

  /// How many groups this person is already a member of.
  final int memberOf;

  /// Whether they already sit at the five-group limit (accepting would refuse).
  final bool atGroupLimit;
}
