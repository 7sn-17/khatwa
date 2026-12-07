/// Maps a row of the `profiles` table (PRD §14.1).
class Profile {
  const Profile({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.totalPointsLifetime = 0,
  });

  final String id;
  final String displayName;

  /// Google profile URL, or an ImageKit URL in a later phase. Text only.
  final String? avatarUrl;

  /// Stored for the future; NOT used for ranking (PRD §11.2).
  final int totalPointsLifetime;

  factory Profile.fromMap(Map<String, dynamic> map) => Profile(
    id: map['id'] as String,
    displayName: (map['display_name'] ?? '') as String,
    avatarUrl: map['avatar_url'] as String?,
    totalPointsLifetime: (map['total_points_lifetime'] ?? 0) as int,
  );

  Profile copyWith({String? displayName, String? avatarUrl}) => Profile(
    id: id,
    displayName: displayName ?? this.displayName,
    avatarUrl: avatarUrl ?? this.avatarUrl,
    totalPointsLifetime: totalPointsLifetime,
  );
}
