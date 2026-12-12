/// One row of the discovery list the Groups tab shows (maps
/// `public_groups_list`, PRD §6.2).
///
/// The RPC is `SECURITY DEFINER` because RLS hides groups the caller is not in
/// yet, and it deliberately never returns the invite code. `isMember` and
/// `isFull` are computed by the server too, so the list shows the right state
/// per card without re-deriving a rule the server owns — and without a second
/// call per group.
class PublicGroup {
  /// Creates one discovery row.
  const PublicGroup({
    required this.id,
    required this.name,
    required this.pagesPerDay,
    required this.memberCount,
    required this.isMember,
    required this.isFull,
    this.adminName,
    this.adminAvatarUrl,
    this.cover,
    this.iconName,
    this.pictureUrl,
  });

  /// Decodes one `public_groups_list` row.
  factory PublicGroup.fromJson(Map<String, Object?> json) => PublicGroup(
    id: json['id']! as String,
    name: json['name']! as String,
    pagesPerDay: (json['pages_per_day'] as int?) ?? 1,
    memberCount: (json['member_count'] as int?) ?? 0,
    isMember: (json['is_member'] as bool?) ?? false,
    isFull: (json['is_full'] as bool?) ?? false,
    adminName: json['admin_name'] as String?,
    adminAvatarUrl: json['admin_avatar_url'] as String?,
    cover: json['cover'] as int?,
    iconName: json['icon_name'] as String?,
    pictureUrl: json['picture_url'] as String?,
  );

  /// The group's id.
  final String id;

  /// The group's name.
  final String name;

  /// Pages the group reads each day.
  final int pagesPerDay;

  /// How many members it has today (banned members excluded).
  final int memberCount;

  /// The caller is already a member: the card opens the group instead of
  /// offering to join it.
  final bool isMember;

  /// The group already has its ten members, so a join would be refused.
  final bool isFull;

  /// The admin's display name, for the card's meta line.
  final String? adminName;

  /// The admin's picture, when they have one.
  final String? adminAvatarUrl;

  /// The group's cover-palette index, so its card wears the colour it chose.
  final int? cover;

  /// The group's chosen icon name, so its card wears the glyph it chose.
  final String? iconName;

  /// The group's uploaded picture; it wins over the gradient + icon.
  final String? pictureUrl;
}
