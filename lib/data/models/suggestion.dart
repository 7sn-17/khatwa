/// One public suggestion on the «رأيك مسموع» board.
///
/// For a member this model carries **no** author: the public read has no such
/// field, so there is nothing to hide and nothing to render. The app admin's
/// own read (`admin_list_suggestions`) is the one that returns [author], and
/// [adminReply] comes back to everyone — a reply is public, and it is the only
/// way the board talks back.
///
/// Rank is the position in the list, derived by the screen, never stored here.
/// `created_at` / `completed_at` exist in the database for ordering only; they
/// are deliberately not shown — no «قبل يومين» anywhere.
class Suggestion {
  /// Creates one suggestion.
  const Suggestion({
    required this.id,
    required this.title,
    required this.body,
    required this.category,
    required this.status,
    required this.likesCount,
    required this.likedByMe,
    this.adminReply,
    this.author,
  });

  /// Decodes a row. [author] is present only in the admin's read, and
  /// [adminReply] in both.
  factory Suggestion.fromJson(Map<String, Object?> json) => Suggestion(
    id: json['id']! as String,
    title: (json['title'] as String?) ?? '',
    body: (json['body'] as String?) ?? '',
    category: SuggestionCategory.fromWire(json['category'] as String?),
    status: SuggestionStatus.fromWire(json['status'] as String?),
    likesCount: (json['likes_count'] as num?)?.toInt() ?? 0,
    likedByMe: json['liked_by_me'] == true,
    adminReply: switch (json['admin_reply']) {
      final String reply when reply.trim().isNotEmpty => reply,
      _ => null,
    },
    author: json['author'] is Map
        ? SuggestionAuthor.fromJson(
            Map<String, Object?>.from(json['author']! as Map),
          )
        : null,
  );

  /// The row's id — also the card's `ValueKey`, so a re-sort moves the card it
  /// already has instead of rebuilding it.
  final String id;

  /// The suggestion, 8..60 characters.
  final String title;

  /// The explanation, optional (0..300 characters).
  final String body;

  /// Which of the four kinds it is.
  final SuggestionCategory category;

  /// Where it sits: new, in progress, or implemented.
  final SuggestionStatus status;

  /// The server's own like total — never a number the phone computed.
  final int likesCount;

  /// Whether the caller is one of the likers.
  final bool likedByMe;

  /// The administrator's public reply, when there is one. Every member reads
  /// it; only the app admin writes it.
  final String? adminReply;

  /// Who wrote it, for the app admin alone. Null for everyone else, because the
  /// public read does not return it.
  final SuggestionAuthor? author;

  /// The same suggestion with some fields replaced, used by the optimistic
  /// like, the admin's state changes and a posted reply.
  Suggestion copyWith({
    String? title,
    String? body,
    SuggestionCategory? category,
    SuggestionStatus? status,
    int? likesCount,
    bool? likedByMe,
    String? adminReply,
  }) => Suggestion(
    id: id,
    title: title ?? this.title,
    body: body ?? this.body,
    category: category ?? this.category,
    status: status ?? this.status,
    likesCount: likesCount ?? this.likesCount,
    likedByMe: likedByMe ?? this.likedByMe,
    adminReply: adminReply ?? this.adminReply,
    author: author,
  );
}

/// Who wrote a suggestion — for the app admin's read alone.
///
/// The public board has no sender by design, so this is filled only by
/// `admin_list_suggestions`, which is guarded by the `forbidden` check and
/// revoked from every client role.
class SuggestionAuthor {
  /// Creates one author.
  const SuggestionAuthor({
    required this.id,
    required this.displayName,
    this.avatarUrl,
    this.email,
  });

  /// Decodes the admin read's `author` object.
  factory SuggestionAuthor.fromJson(Map<String, Object?> json) =>
      SuggestionAuthor(
        id: (json['id'] as String?) ?? '',
        displayName: (json['display_name'] as String?) ?? '',
        avatarUrl: json['avatar_url'] as String?,
        email: json['email'] as String?,
      );

  /// The member's profile id.
  final String id;

  /// The name the app shows everywhere else.
  final String displayName;

  /// Their photo, when they have one.
  final String? avatarUrl;

  /// Their account address. Shown to the app admin only, and only so a report
  /// or a support question can be matched to a person.
  final String? email;
}

/// The four kinds a suggestion can be.
enum SuggestionCategory {
  /// Something new to build.
  newFeature('new_feature'),

  /// Something that exists and should get better.
  improvement('improvement'),

  /// Something that is broken.
  problem('problem'),

  /// Anything else.
  other('other');

  SuggestionCategory(this.wire);

  /// The value the server stores and validates.
  final String wire;

  /// The category for a stored value; anything unknown reads as [other], so a
  /// future value can never break the screen.
  static SuggestionCategory fromWire(String? wire) =>
      SuggestionCategory.values.firstWhere(
        (value) => value.wire == wire,
        orElse: () => SuggestionCategory.other,
      );
}

/// Where a suggestion sits on the board.
enum SuggestionStatus {
  /// New, no badge.
  open('open'),

  /// The admin started on it: gold, with the calm bar.
  inProgress('in_progress'),

  /// Implemented: it lives in the section at the bottom.
  done('done');

  SuggestionStatus(this.wire);

  /// The value the server stores and validates.
  final String wire;

  /// The status for a stored value; anything unknown reads as [open].
  static SuggestionStatus fromWire(String? wire) =>
      SuggestionStatus.values.firstWhere(
        (value) => value.wire == wire,
        orElse: () => SuggestionStatus.open,
      );
}

/// How the active list is ordered. Not content filters: the board itself is one
/// list, and this only changes the order of what is already there.
enum SuggestionSort {
  /// Most liked first, newest on a tie (the default).
  likes('likes'),

  /// Most recent first.
  newest('newest');

  SuggestionSort(this.wire);

  /// The value the server orders by.
  final String wire;
}
