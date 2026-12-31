/// The app-admin dashboard's server rows (Stage D.2).
///
/// Every value here is the server's: the dashboard never invents a number, a
/// name or a state. Each model is built from exactly one RPC's row, so the
/// shape of the read is visible in the shape of the object.
library;

/// The four headline numbers, from the one `admin_stats` row.
///
/// `totalPages` is cumulative (it never decreases when a khatmah restarts) and
/// `completedKhatmahs` counts each finished reading cycle once — the server
/// keeps both as counters, so reading them costs one row and no scan.
class AdminStats {
  /// Creates the headline numbers.
  const AdminStats({
    required this.totalUsers,
    required this.totalGroups,
    required this.totalPages,
    required this.completedKhatmahs,
    required this.updatedAt,
  });

  /// Decodes one `admin_stats_get` row.
  factory AdminStats.fromJson(Map<String, Object?> json) => AdminStats(
    totalUsers: (json['total_users'] as num?)?.toInt() ?? 0,
    totalGroups: (json['total_groups'] as num?)?.toInt() ?? 0,
    totalPages: (json['total_pages'] as num?)?.toInt() ?? 0,
    completedKhatmahs: (json['completed_khatmahs'] as num?)?.toInt() ?? 0,
    updatedAt: DateTime.parse(json['updated_at']! as String),
  );

  /// Registered users.
  final int totalUsers;

  /// Groups that are not deleted.
  final int totalGroups;

  /// Wird pages read across the app, cumulative.
  final int totalPages;

  /// Khatmahs completed across the app.
  final int completedKhatmahs;

  /// When the server last reconciled the counters.
  final DateTime updatedAt;
}

/// One group, as the dashboard's list shows it (`admin_groups_list`).
///
/// `memberCount` is the cached column, not a count per row — and it is what the
/// card's fill bar and the «الأعضاء N من M» line read.
class AdminGroupRow {
  /// Creates one group row.
  const AdminGroupRow({
    required this.id,
    required this.name,
    required this.adminName,
    required this.memberCount,
    required this.maxMembers,
    required this.pagesPerDay,
    required this.isPublic,
    required this.joinPolicy,
    required this.currentGroupPage,
    required this.khatmahNumber,
    required this.createdAt,
    this.pictureUrl,
    this.iconName,
    this.cover,
    this.status = 'active',
  });

  /// Decodes one `admin_groups_list` row.
  factory AdminGroupRow.fromJson(Map<String, Object?> json) => AdminGroupRow(
    id: json['id']! as String,
    name: (json['name'] as String?) ?? '',
    adminName: (json['admin_name'] as String?) ?? '',
    memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
    maxMembers: (json['max_members'] as num?)?.toInt() ?? 10,
    pagesPerDay: (json['pages_per_day'] as num?)?.toInt() ?? 0,
    isPublic: (json['type'] as String?) == 'public',
    joinPolicy: (json['join_policy'] as String?) ?? 'code',
    currentGroupPage: (json['current_group_page'] as num?)?.toInt() ?? 0,
    khatmahNumber: (json['khatmah_number'] as num?)?.toInt() ?? 1,
    createdAt: DateTime.parse(json['created_at']! as String),
    pictureUrl: json['picture_url'] as String?,
    iconName: json['icon_name'] as String?,
    cover: (json['cover'] as num?)?.toInt(),
    status: (json['status'] as String?) ?? 'active',
  );

  /// The group's id.
  final String id;

  /// Its name.
  final String name;

  /// The owner's display name.
  final String adminName;

  /// Members, from the cached count.
  final int memberCount;

  /// The group's ceiling.
  final int maxMembers;

  /// Pages the group assigns per day.
  final int pagesPerDay;

  /// Public or private.
  final bool isPublic;

  /// `open` / `code` / `approval`.
  final String joinPolicy;

  /// Where the current khatmah has reached.
  final int currentGroupPage;

  /// Which khatmah round this is.
  final int khatmahNumber;

  /// When the group was founded.
  final DateTime createdAt;

  /// The group's picture, when it has one.
  final String? pictureUrl;

  /// The group's chosen icon name.
  final String? iconName;

  /// The group's cover index.
  final int? cover;

  /// `active` or `finished`.
  final String status;

  /// Whether the group has reached its ceiling.
  bool get isFull => memberCount >= maxMembers;

  /// How much of the 604-page cycle is done.
  double get khatmahProgress => (currentGroupPage / 604).clamp(0, 1);

  /// A copy with a new member ceiling and count, for an in-place update after a
  /// limit change (no reload, no traffic).
  AdminGroupRow withLimit({required int maxMembers, int? memberCount}) =>
      AdminGroupRow(
        id: id,
        name: name,
        adminName: adminName,
        memberCount: memberCount ?? this.memberCount,
        maxMembers: maxMembers,
        pagesPerDay: pagesPerDay,
        isPublic: isPublic,
        joinPolicy: joinPolicy,
        currentGroupPage: currentGroupPage,
        khatmahNumber: khatmahNumber,
        createdAt: createdAt,
        pictureUrl: pictureUrl,
        iconName: iconName,
        cover: cover,
        status: status,
      );
}

/// One member of a group, read when the app admin opens the group
/// (`admin_group_members`).
class AdminGroupMemberRow {
  /// Creates one roster row.
  const AdminGroupMemberRow({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.personalStreak,
    required this.isBanned,
    required this.joinedAt,
    this.avatarUrl,
    this.streakFrozen = false,
  });

  /// Decodes one `admin_group_members` row.
  factory AdminGroupMemberRow.fromJson(Map<String, Object?> json) =>
      AdminGroupMemberRow(
        userId: json['user_id']! as String,
        displayName: (json['display_name'] as String?) ?? '',
        role: (json['role'] as String?) ?? 'member',
        personalStreak: (json['personal_streak'] as num?)?.toInt() ?? 0,
        isBanned: (json['is_banned'] as bool?) ?? false,
        joinedAt: DateTime.parse(json['joined_at']! as String),
        avatarUrl: json['avatar_url'] as String?,
        streakFrozen: json['streak_frozen'] == true,
      );

  /// The member's id.
  final String userId;

  /// Their display name.
  final String displayName;

  /// `owner` / `admin` / `member`.
  final String role;

  /// Their personal streak.
  final int personalStreak;

  /// Whether their latest settled day was protected by a freeze.
  final bool streakFrozen;

  /// Whether they are banned from the group.
  final bool isBanned;

  /// When they joined.
  final DateTime joinedAt;

  /// Their avatar, when they have one.
  final String? avatarUrl;
}

/// One user, as the dashboard's list shows them (`admin_users_list`).
///
/// The email is administration data; no address, device id or reading detail
/// travels with it.
class AdminUserRow {
  /// Creates one user row.
  const AdminUserRow({
    required this.id,
    required this.displayName,
    required this.isAppAdmin,
    required this.isBanned,
    required this.groupsCount,
    required this.pagesRead,
    required this.createdAt,
    this.email,
    this.avatarUrl,
    this.isVerifiedOwner = false,
    this.verificationBadge = 'none',
  });

  /// Decodes one `admin_users_list` row.
  factory AdminUserRow.fromJson(Map<String, Object?> json) => AdminUserRow(
    id: json['id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    isAppAdmin: (json['is_app_admin'] as bool?) ?? false,
    isBanned: (json['is_banned'] as bool?) ?? false,
    groupsCount: (json['groups_count'] as num?)?.toInt() ?? 0,
    pagesRead: (json['pages_read'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.parse(json['created_at']! as String),
    email: json['email'] as String?,
    avatarUrl: json['avatar_url'] as String?,
    isVerifiedOwner: json['is_verified_owner'] == true,
    verificationBadge: (json['verification_badge'] as String?) ?? 'none',
  );

  /// The user's id.
  final String id;

  /// Their display name.
  final String displayName;

  /// Whether they are an app admin.
  final bool isAppAdmin;

  /// Whether their account is banned.
  final bool isBanned;

  /// Groups they are an active member of.
  final int groupsCount;

  /// Pages they read across every group, cumulative.
  final int pagesRead;

  /// When they registered.
  final DateTime createdAt;

  /// Their email, as administration data.
  final String? email;

  /// Their avatar, when they have one.
  final String? avatarUrl;

  /// Whether the server marks this account as the app owner (gold badge).
  final bool isVerifiedOwner;

  /// The raw manual verification flag: `none`, `gray`, or `blue`.
  final String verificationBadge;

  /// A copy with the ban state flipped, for an in-place update after a ban.
  AdminUserRow withBanned(bool banned) => AdminUserRow(
    id: id,
    displayName: displayName,
    isAppAdmin: isAppAdmin,
    isBanned: banned,
    groupsCount: groupsCount,
    pagesRead: pagesRead,
    createdAt: createdAt,
    email: email,
    avatarUrl: avatarUrl,
    isVerifiedOwner: isVerifiedOwner,
    verificationBadge: verificationBadge,
  );

  /// A copy with the manual verification badge replaced in place.
  AdminUserRow withVerificationBadge(String badge) => AdminUserRow(
    id: id,
    displayName: displayName,
    isAppAdmin: isAppAdmin,
    isBanned: isBanned,
    groupsCount: groupsCount,
    pagesRead: pagesRead,
    createdAt: createdAt,
    email: email,
    avatarUrl: avatarUrl,
    isVerifiedOwner: isVerifiedOwner,
    verificationBadge: badge,
  );
}

/// One in-app announcement waiting to be shown once, on entry
/// (`my_popup_notifications`).
class PopupAnnouncement {
  /// Creates one announcement.
  const PopupAnnouncement({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    this.data = const <String, Object?>{},
  });

  /// Decodes one `my_popup_notifications` row.
  factory PopupAnnouncement.fromJson(Map<String, Object?> json) =>
      PopupAnnouncement(
        id: (json['id']! as num).toInt(),
        type: (json['type'] as String?) ?? '',
        title: (json['title'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        data: Map<String, Object?>.from(
          (json['data'] as Map?) ?? const <String, Object?>{},
        ),
      );

  /// The notification row's id (the "seen" key).
  final int id;

  /// `member_limit_approved` / `member_limit_request_rejected` /
  /// `app_announcement` / `season_announcement`.
  final String type;

  /// The server's own headline.
  final String title;

  /// The server's own body.
  final String body;

  /// Structured payload for rich in-app announcements (season top three).
  final Map<String, Object?> data;
}

/// How a dashboard message reaches people.
enum AdminChannel {
  /// A centred announcement popup on each member's next entry.
  inApp('in_app'),

  /// A system notification on the phone.
  push('push');

  AdminChannel(this.wire);

  /// The value the server stores.
  final String wire;
}

/// Which outcome a request filter asks for.
enum AdminRequestFilter {
  /// Everything.
  all,

  /// Waiting for a decision.
  pending,

  /// Approved or rejected.
  decided,
}

/// How a list is drawn.
enum AdminListMode {
  /// One card per row.
  list,

  /// Two (or three, on wide screens) cards abreast.
  grid,
}
