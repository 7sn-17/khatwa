/// The caller's latest member-limit request for one group
/// (`my_member_limit_request`).
///
/// The screen shows its status instead of pretending the request never
/// happened: «قيد المراجعة» while it is pending, «تمت الموافقة» / «رُفض» once
/// the app admin settles it.
class MemberLimitRequest {
  /// Creates the request view.
  const MemberLimitRequest({
    required this.id,
    required this.requestedLimit,
    required this.reason,
    required this.status,
    this.reviewedAt,
  });

  /// Decodes the single `my_member_limit_request` row.
  factory MemberLimitRequest.fromJson(Map<String, Object?> json) =>
      MemberLimitRequest(
        id: json['id']! as String,
        requestedLimit: (json['requested_limit'] as num?)?.toInt() ?? 0,
        reason: (json['reason'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'pending',
        reviewedAt: json['reviewed_at'] == null
            ? null
            : DateTime.parse(json['reviewed_at']! as String),
      );

  final String id;
  final int requestedLimit;

  /// The written reason the app admin decides with (required server-side).
  final String reason;

  /// `pending`, `approved` or `rejected`.
  final String status;
  final DateTime? reviewedAt;

  /// Whether the app admin has not answered it yet.
  bool get isPending => status == 'pending';
}
