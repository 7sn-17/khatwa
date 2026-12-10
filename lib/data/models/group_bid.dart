/// One bid, as `group_bids` reports it (PRD §6.4).
///
/// It carries **both** states on purpose: `active` is «مزايد ولم يُنهِ» — a bid
/// that does not count yet, because a bid counts only when the wird behind it
/// is finished — and `completed` is the one that is scored. The row also
/// carries the bidder's name and whether it is the caller's own, so a member
/// who is no longer in the day view can still be named, and the sheet can offer
/// to change or cancel the caller's own bid.
class GroupBid {
  /// Creates a bid row.
  const GroupBid({
    required this.id,
    required this.userId,
    required this.displayName,
    required this.extraPages,
    required this.counts,
    required this.isMe,
    this.avatarUrl,
    this.finishedAt,
    this.startPage,
    this.endPage,
  });

  /// Decodes one `group_bids` row.
  factory GroupBid.fromJson(Map<String, Object?> json) => GroupBid(
    id: json['bid_id']! as String,
    userId: json['bidder_id']! as String,
    displayName: (json['display_name'] as String?) ?? '',
    avatarUrl: json['avatar_url'] as String?,
    extraPages: (json['extra_pages'] as num?)?.toInt() ?? 0,
    counts: json['bid_status'] == 'completed',
    isMe: (json['is_me'] as bool?) ?? false,
    finishedAt: json['finished_at'] == null
        ? null
        : DateTime.parse(json['finished_at']! as String),
    startPage: (json['bid_start_page'] as num?)?.toInt(),
    endPage: (json['bid_end_page'] as num?)?.toInt(),
  );

  /// The bid's id — what the sheet cancels or changes.
  final String id;

  /// The bidder.
  final String userId;

  /// The bidder's name at read time.
  final String displayName;

  /// The bidder's picture, when they have one.
  final String? avatarUrl;

  /// The extra pages bid for.
  final int extraPages;

  /// Whether the wird behind it is finished, i.e. whether the bid counts.
  final bool counts;

  /// Whether this is the caller's own bid.
  final bool isMe;

  /// When the bid started counting (the wird's finish), if it does.
  final DateTime? finishedAt;

  /// The first page the bid added, when the server reported it.
  final int? startPage;

  /// The last page the bid added, when the server reported it.
  final int? endPage;
}
