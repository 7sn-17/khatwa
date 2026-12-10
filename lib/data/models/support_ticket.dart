/// Support is one-way: the admin asks, the platform admin replies, the admin
/// reads. These are the three shapes the Support tab renders.
///
/// The words are the server's own — the reply body is what arrived — and the
/// read state is `support_replies.read_at`, so the badge clears for real.
class SupportTicketSummary {
  /// Creates one list row.
  const SupportTicketSummary({
    required this.id,
    required this.subject,
    required this.status,
    required this.hasReply,
    required this.unread,
    required this.minutesAgo,
    required this.dayOffset,
    this.groupId,
    this.lastActivityAt,
    this.lastReplyPreview,
  });

  /// Decodes one `my_support_tickets` row.
  factory SupportTicketSummary.fromJson(Map<String, Object?> json) =>
      SupportTicketSummary(
        id: json['id']! as String,
        groupId: json['group_id'] as String?,
        subject: (json['subject'] as String?) ?? '',
        status: (json['status'] as String?) ?? 'open',
        hasReply: (json['has_reply'] as bool?) ?? false,
        unread: (json['unread'] as bool?) ?? false,
        minutesAgo: (json['minutes_ago'] as num?)?.toInt() ?? 0,
        dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
        lastActivityAt: json['last_activity_at'] == null
            ? null
            : DateTime.parse(json['last_activity_at']! as String),
        lastReplyPreview: json['last_reply_preview'] as String?,
      );

  final String id;
  final String? groupId;
  final String subject;
  final String status;

  /// Whether support has answered at all (a card with no reply says «بانتظار
  /// الرد»).
  final bool hasReply;

  /// Whether support's latest reply has not been read yet.
  final bool unread;

  /// How long ago the last activity was, against the server's Damascus clock.
  final int minutesAgo;

  /// 0 = today in Damascus, 1 = yesterday.
  final int dayOffset;
  final DateTime? lastActivityAt;
  final String? lastReplyPreview;
}

/// One support reply, as the detail view renders it.
class SupportReplyEntry {
  /// Creates a reply row.
  const SupportReplyEntry({
    required this.id,
    required this.body,
    required this.read,
    this.createdAt,
  });

  /// Decodes one reply from the `support_ticket` document.
  factory SupportReplyEntry.fromJson(Map<String, Object?> json) =>
      SupportReplyEntry(
        id: json['id']! as String,
        body: (json['body'] as String?) ?? '',
        read: (json['read'] as bool?) ?? false,
        createdAt: json['created_at'] == null
            ? null
            : DateTime.parse(json['created_at']! as String),
      );

  final String id;
  final String body;
  final bool read;
  final DateTime? createdAt;
}

/// One ticket with its replies — the whole card, in one call.
class SupportTicketDetail {
  /// Creates the detail.
  const SupportTicketDetail({
    required this.id,
    required this.subject,
    required this.body,
    required this.status,
    required this.replies,
    this.groupId,
  });

  /// Decodes the `support_ticket` jsonb document.
  factory SupportTicketDetail.fromJson(Map<String, Object?> json) {
    final ticket = (json['ticket'] as Map<String, Object?>?) ?? const {};
    final replies = (json['replies'] as List<dynamic>?) ?? const [];
    return SupportTicketDetail(
      id: ticket['id']! as String,
      groupId: ticket['group_id'] as String?,
      subject: (ticket['subject'] as String?) ?? '',
      body: (ticket['body'] as String?) ?? '',
      status: (ticket['status'] as String?) ?? 'open',
      replies: <SupportReplyEntry>[
        for (final reply in replies)
          SupportReplyEntry.fromJson(reply as Map<String, Object?>),
      ],
    );
  }

  final String id;
  final String? groupId;
  final String subject;

  /// What the admin wrote when they opened the ticket.
  final String body;
  final String status;
  final List<SupportReplyEntry> replies;

  /// Whether support has answered yet.
  bool get hasReply => replies.isNotEmpty;
}
