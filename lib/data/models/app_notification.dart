/// One notification the member really received (maps `my_notifications`).
///
/// [title] and [body] are the words the member was **actually sent**: the
/// `send-notifications` Edge Function renders them per type when it delivers
/// the push and writes them back onto the row, and the read only lists rows
/// that were sent. So this is not the app inventing copy — it is what arrived.
///
/// [minutesAgo], [dayOffset] and [clock] are the server's Damascus facts, so
/// «قبل ساعتين» and «أمس» stay right on a phone whose clock is wrong or whose
/// timezone is different.
class AppNotification {
  /// Creates one notification row.
  const AppNotification({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.minutesAgo,
    required this.dayOffset,
    required this.read,
    this.sentAt,
    this.groupId,
  });

  /// Decodes one `my_notifications` row.
  factory AppNotification.fromJson(Map<String, Object?> json) =>
      AppNotification(
        id: (json['id']! as num).toInt(),
        type: json['type']! as String,
        title: (json['title'] as String?) ?? '',
        body: (json['body'] as String?) ?? '',
        groupId: json['group_id'] as String?,
        minutesAgo: (json['minutes_ago'] as num?)?.toInt() ?? 0,
        dayOffset: (json['day_offset'] as num?)?.toInt() ?? 0,
        sentAt: json['sent_at'] == null
            ? null
            : DateTime.parse(json['sent_at']! as String),
        read: json['read_at'] != null,
      );

  /// The row id — what marking it read sends back.
  final int id;

  /// The server's type (`wird`, `friend_bid`, `freeze_available`, …): the
  /// screen maps it to a kind pill and a tile, and never guesses the event.
  final String type;

  /// The notification's headline, written by the server on delivery.
  final String title;

  /// Its detail line, when the server wrote one.
  final String body;

  /// The group it is about, when it is about one.
  final String? groupId;

  /// How many minutes ago it was sent, against the server's Damascus clock.
  final int minutesAgo;

  /// `0` means today in Damascus, `1` yesterday, and so on.
  final int dayOffset;

  /// When the server sent it.
  final DateTime? sentAt;

  /// Whether the member has already read it.
  final bool read;
}
