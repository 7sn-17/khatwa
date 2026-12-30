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
    required this.countedPages,
    required this.counts,
    required this.isMe,
    this.avatarUrl,
    this.finishedAt,
    this.startPage,
    this.endPage,
    this.isTransfer = false,
    this.activeBidId,
    this.activePages = 0,
    this.activeStartPage,
    this.activeEndPage,
  });

  /// Decodes one `group_bids` row.
  ///
  /// `counted_pages` is the part of the day that scored (the completed
  /// sessions); `extra_pages` is the day's total. They differ only while a
  /// session is still open, and an older server that does not send
  /// `counted_pages` falls back to the old one-row reading of the row.
  factory GroupBid.fromJson(Map<String, Object?> json) {
    final extra = (json['extra_pages'] as num?)?.toInt() ?? 0;
    final completed = json['bid_status'] == 'completed';
    return GroupBid(
      id: json['bid_id']! as String,
      userId: json['bidder_id']! as String,
      displayName: (json['display_name'] as String?) ?? '',
      avatarUrl: json['avatar_url'] as String?,
      extraPages: extra,
      countedPages:
          (json['counted_pages'] as num?)?.toInt() ?? (completed ? extra : 0),
      counts: completed,
      isMe: (json['is_me'] as bool?) ?? false,
      finishedAt: json['finished_at'] == null
          ? null
          : DateTime.parse(json['finished_at']! as String),
      startPage: (json['bid_start_page'] as num?)?.toInt(),
      endPage: (json['bid_end_page'] as num?)?.toInt(),
      isTransfer: json['is_transfer'] == true,
      activeBidId: json['active_bid_id'] as String?,
      activePages: (json['active_pages'] as num?)?.toInt() ?? 0,
      activeStartPage: (json['active_start_page'] as num?)?.toInt(),
      activeEndPage: (json['active_end_page'] as num?)?.toInt(),
    );
  }

  /// Encodes the row for the local offline cache.
  Map<String, Object?> toJson() => <String, Object?>{
    'bid_id': id,
    'bidder_id': userId,
    'display_name': displayName,
    'avatar_url': avatarUrl,
    'extra_pages': extraPages,
    'counted_pages': countedPages,
    'bid_status': counts ? 'completed' : 'active',
    'finished_at': finishedAt?.toIso8601String(),
    'bid_start_page': startPage,
    'bid_end_page': endPage,
    'is_me': isMe,
    'is_transfer': isTransfer,
    'active_bid_id': activeBidId,
    'active_pages': activePages,
    'active_start_page': activeStartPage,
    'active_end_page': activeEndPage,
  };

  /// A copy with new bid totals (used by the offline optimistic overlay).
  GroupBid copyWith({
    String? id,
    int? extraPages,
    int? countedPages,
    bool? counts,
    String? activeBidId,
    int? activePages,
    int? activeStartPage,
    int? activeEndPage,
    int? startPage,
    int? endPage,
    DateTime? finishedAt,
  }) => GroupBid(
    id: id ?? this.id,
    userId: userId,
    displayName: displayName,
    extraPages: extraPages ?? this.extraPages,
    countedPages: countedPages ?? this.countedPages,
    counts: counts ?? this.counts,
    isMe: isMe,
    avatarUrl: avatarUrl,
    finishedAt: finishedAt ?? this.finishedAt,
    startPage: startPage ?? this.startPage,
    endPage: endPage ?? this.endPage,
    isTransfer: isTransfer,
    activeBidId: activeBidId ?? this.activeBidId,
    activePages: activePages ?? this.activePages,
    activeStartPage: activeStartPage ?? this.activeStartPage,
    activeEndPage: activeEndPage ?? this.activeEndPage,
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
  ///
  /// With several sessions a day this is the day's total: every session summed,
  /// open or confirmed.
  final int extraPages;

  /// The part of [extraPages] that has actually scored — the completed
  /// sessions. The difference is what is still open, and what
  /// «أنهيت مزايدتي» has left to confirm.
  final int countedPages;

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

  /// A joiner's already-read pages ahead of the new group, shown as completed
  /// bidding without points. It is display-only: the member's own bid controls
  /// ignore it (the next real bid still edits/confirms normally).
  final bool isTransfer;

  /// The open session's own id/pages/range (null/0 when none).
  final String? activeBidId;
  final int activePages;
  final int? activeStartPage;
  final int? activeEndPage;
}
