/// One public suggestion on the «رأيك مسموع» board.
///
/// This is the whole model, on purpose. It carries **no** author name, no
/// avatar, no `isMine` and no date: the feature has no sender, so there is
/// nothing to hide and nothing to render — and the server's read shape has no
/// such field to begin with (`supabase/migrations/*_batch_7_suggestions.sql`).
/// Rank is the position in the list, derived by the screen, never stored here.
///
/// `created_at` / `completed_at` exist in the database for ordering only; they
/// are deliberately not returned and never shown — no «قبل يومين» anywhere.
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
  });

  /// Decodes the one public shape the RPCs return.
  factory Suggestion.fromJson(Map<String, Object?> json) => Suggestion(
    id: json['id']! as String,
    title: (json['title'] as String?) ?? '',
    body: (json['body'] as String?) ?? '',
    category: SuggestionCategory.fromWire(json['category'] as String?),
    status: SuggestionStatus.fromWire(json['status'] as String?),
    likesCount: (json['likes_count'] as num?)?.toInt() ?? 0,
    likedByMe: json['liked_by_me'] == true,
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

  /// The same suggestion with some fields replaced, used by the optimistic
  /// like and by the admin's state changes.
  Suggestion copyWith({
    String? title,
    String? body,
    SuggestionCategory? category,
    SuggestionStatus? status,
    int? likesCount,
    bool? likedByMe,
  }) => Suggestion(
    id: id,
    title: title ?? this.title,
    body: body ?? this.body,
    category: category ?? this.category,
    status: status ?? this.status,
    likesCount: likesCount ?? this.likesCount,
    likedByMe: likedByMe ?? this.likedByMe,
  );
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

  const SuggestionCategory(this.wire);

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

  const SuggestionStatus(this.wire);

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

  const SuggestionSort(this.wire);

  /// The value the server orders by.
  final String wire;
}
