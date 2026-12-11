/// One live join request the caller has made and is still waiting on
/// (maps `my_join_requests`).
///
/// A private group with the `approval` policy answers a code join with a
/// request instead of a membership: the row stays `pending` until the
/// moderator decides, or the caller withdraws it. The RPC returns only the
/// caller's own rows, so this is never another person's request.
class PendingJoinRequest {
  /// Creates one pending request.
  const PendingJoinRequest({
    required this.id,
    required this.groupId,
    required this.groupName,
    required this.pagesPerDay,
    this.adminName,
    this.requestedAt,
  });

  /// Decodes one `my_join_requests` row.
  factory PendingJoinRequest.fromJson(Map<String, Object?> json) =>
      PendingJoinRequest(
        id: json['id']! as String,
        groupId: json['group_id']! as String,
        groupName: (json['group_name'] as String?) ?? '',
        pagesPerDay: (json['pages_per_day'] as num?)?.toInt() ?? 1,
        adminName: json['admin_name'] as String?,
        requestedAt: json['requested_at'] == null
            ? null
            : DateTime.parse(json['requested_at']! as String),
      );

  /// The request's id — what `cancel_join_request` withdraws it with.
  final String id;

  /// The group the request is for.
  final String groupId;

  /// The group's name, as the server spells it.
  final String groupName;

  /// Pages the group reads each day.
  final int pagesPerDay;

  /// The group admin's display name, when they have one.
  final String? adminName;

  /// When the request was made, from the server's own clock.
  final DateTime? requestedAt;
}
