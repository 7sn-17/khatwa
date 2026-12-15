/// One report, as the admin queue reads it.
///
/// The reporter's identity **is** part of this shape: it is returned to that
/// group's own admins — they are the ones who act on it — and to app admins.
/// It is never returned to the target, and a regular member cannot read this at
/// all (the RPC refuses them), so there is nothing here for a screen to leak.
class AdminReport {
  /// Creates a report row.
  const AdminReport({
    required this.id,
    required this.status,
    required this.category,
    required this.reason,
    required this.createdAt,
    required this.reportedName,
    required this.reporterName,
    this.groupId,
    this.groupName,
    this.reporterId,
    this.reporterAvatar,
    this.reportedId,
    this.reportedAvatar,
    this.details,
    this.resolution,
  });

  /// Decodes one `admin_report_list` row.
  factory AdminReport.fromJson(Map<String, Object?> json) => AdminReport(
    id: json['id']! as String,
    status: (json['status'] as String?) ?? 'open',
    category: (json['category'] as String?) ?? 'other',
    reason: (json['reason'] as String?) ?? '',
    details: json['details'] as String?,
    resolution: json['resolution'] as String?,
    createdAt: DateTime.tryParse('${json['created_at']}') ?? DateTime(1970),
    groupId: json['group_id'] as String?,
    groupName: json['group_name'] as String?,
    reporterId: json['reporter_id'] as String?,
    reporterName: (json['reporter_name'] as String?) ?? '',
    reporterAvatar: json['reporter_avatar'] as String?,
    reportedId: json['reported_id'] as String?,
    reportedName: (json['reported_name'] as String?) ?? '',
    reportedAvatar: json['reported_avatar'] as String?,
  );

  /// The row id.
  final String id;

  /// `open` / `reviewed` / `actioned` / `dismissed`.
  final String status;

  /// `inappropriate` / `harassment` / `spam` / `cheating` / `other`.
  final String category;

  /// The category the reporter picked, in their own words.
  final String reason;

  /// What they added, if anything.
  final String? details;

  /// How an admin settled it, once they have.
  final String? resolution;

  /// When it was filed.
  final DateTime createdAt;

  /// The group it lives in.
  final String? groupId;

  /// That group's name.
  final String? groupName;

  /// Who filed it — visible to that group's admins and to app admins.
  final String? reporterId;

  /// The reporter's name.
  final String reporterName;

  /// The reporter's photo, if any.
  final String? reporterAvatar;

  /// Who it is about.
  final String? reportedId;

  /// The reported member's name.
  final String reportedName;

  /// The reported member's photo, if any.
  final String? reportedAvatar;

  /// Whether it still wants a decision.
  bool get isOpen => status == 'open';
}

/// One penalty, as the admin list reads it.
class AdminPenalty {
  /// Creates a penalty row.
  const AdminPenalty({
    required this.id,
    required this.scope,
    required this.type,
    required this.reason,
    required this.active,
    required this.createdAt,
    required this.targetName,
    this.groupId,
    this.groupName,
    this.targetId,
    this.targetAvatar,
    this.endsAt,
    this.reportId,
    this.liftedAt,
    this.liftReason,
    this.serverNow,
    this.params = const <String, Object?>{},
  });

  /// Decodes one `admin_penalty_list` row.
  factory AdminPenalty.fromJson(Map<String, Object?> json) => AdminPenalty(
    id: json['id']! as String,
    scope: (json['scope'] as String?) ?? 'group',
    type: (json['type'] as String?) ?? 'warning',
    reason: (json['reason'] as String?) ?? '',
    params: switch (json['params']) {
      final Map<String, Object?> map => map,
      _ => const <String, Object?>{},
    },
    active: json['active'] == true,
    createdAt: DateTime.tryParse('${json['created_at']}') ?? DateTime(1970),
    endsAt: DateTime.tryParse('${json['ends_at']}'),
    reportId: json['report_id'] as String?,
    liftedAt: DateTime.tryParse('${json['lifted_at']}'),
    liftReason: json['lift_reason'] as String?,
    serverNow: DateTime.tryParse('${json['server_now']}'),
    groupId: json['group_id'] as String?,
    groupName: json['group_name'] as String?,
    targetId: json['target_id'] as String?,
    targetName: (json['target_name'] as String?) ?? '',
    targetAvatar: json['target_avatar'] as String?,
  );

  /// The row id.
  final String id;

  /// `group` or `app`.
  final String scope;

  /// `warning` / `mute` / `points_deduction` / `pages_reset` / `streak_reset` /
  /// `group_ban` / `app_ban` / `suspend`.
  final String type;

  /// The reason the admin gave — always present, the server requires it.
  final String reason;

  /// Any parameters the decision carried.
  final Map<String, Object?> params;

  /// Whether it is still in force.
  final bool active;

  /// When it started.
  final DateTime createdAt;

  /// When it lapses by itself, if it does.
  final DateTime? endsAt;

  /// The report it settled, if any.
  final String? reportId;

  /// When it was lifted, if it was.
  final DateTime? liftedAt;

  /// Why it was lifted.
  final String? liftReason;

  /// The server's own clock at the moment of the read, carried on every row so
  /// the remaining-time countdown is measured from server time and never from
  /// a device clock that may be wrong.
  final DateTime? serverNow;

  /// The group it applies to (null for an app-wide one).
  final String? groupId;

  /// That group's name.
  final String? groupName;

  /// Who it applies to.
  final String? targetId;

  /// Their name.
  final String targetName;

  /// Their photo, if any.
  final String? targetAvatar;
}
