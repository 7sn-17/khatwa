/// One member-limit request as the app admin's queue returns it
/// (`admin_member_limit_requests`).
///
/// Every value is the server's: the group, who asked, the group's cap now, the
/// number asked for, the written reason, the outcome once there is one, and how
/// long ago the request arrived — measured against the Damascus clock, never
/// the phone's.
class AdminLimitRequest {
  /// Creates one queue row.
  const AdminLimitRequest({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.adminName,
    required this.currentLimit,
    required this.memberCount,
    required this.requestedLimit,
    required this.reason,
    required this.status,
    required this.approvedLimit,
    required this.message,
    required this.minutesAgo,
    required this.dayOffset,
  });

  /// Decodes one `admin_member_limit_requests` row.
  factory AdminLimitRequest.fromJson(Map<String, Object?> json) =>
      AdminLimitRequest(
        id: json['id']! as String,
        groupId: json['group_id']! as String,
        groupName: (json['group_name'] as String?) ?? '',
        adminName: (json['admin_name'] as String?) ?? '',
        currentLimit: (json['current_limit'] as num?)?.toInt() ?? 0,
        memberCount: (json['member_count'] as num?)?.toInt() ?? 0,
        requestedLimit: (json['requested_limit'] as num?)?.toInt() ?? 0,
        reason: (json['reason'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'pending',
        approvedLimit: (json['approved_limit'] as num?)?.toInt(),
        message: json['message'] as String?,
        minutesAgo: (json['minutes_ago'] as num?)?.toInt() ?? 0,
        dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
      );

  final String id;
  final String groupId;
  final String groupName;
  final String adminName;

  /// The group's cap at the moment the request was written.
  final int currentLimit;

  /// The group's member count at the moment the queue was read (the cached
  /// column), so the card can say «الأعضاء N من الحد M».
  final int memberCount;

  /// The number the group admin asked for.
  final int requestedLimit;

  /// Why they asked — required by the server.
  final String reason;

  /// `pending`, `approved` or `rejected`.
  final String status;

  /// The number actually granted, on an approval; null otherwise.
  final int? approvedLimit;

  /// The decision note, on a decided request (the refusal reason on a
  /// rejection); null while it is pending.
  final String? message;

  /// How long ago the request arrived, against the server's clock.
  final int minutesAgo;

  /// 0 = today in Damascus, 1 = yesterday.
  final int dayOffset;
}
