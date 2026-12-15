/// The review lifecycle a piece of Azkar content moves through.
///
/// Two different questions are kept apart on purpose:
///
/// * **content validation** — is the record well formed (ids, text, counts,
///   references)? `AzkarContentValidator` owns this;
/// * **religious verification** — has a named human reviewed the text and its
///   attribution? This file owns the *state* of that review, never its truth.
///
/// A record can therefore never become `verified` by flipping a flag: it needs
/// a [ContentReview] with a named reviewer, and the release validator fails
/// closed without one. Automated checks can prove structure, not authenticity.
library;

/// Where a content record stands in its review lifecycle.
enum ContentStatus {
  /// Work in progress; not ready for review.
  draft('draft'),

  /// Scaffolding that exists only to exercise the architecture.
  placeholder('placeholder'),

  /// Real content, awaiting a human review of text and attribution.
  pendingReview('pending_review'),

  /// Reviewed and approved by a named reviewer.
  verified('verified'),

  /// Reviewed and rejected; kept so the decision has a trace.
  rejected('rejected');

  ContentStatus(this.id);

  /// Stable identifier, used in JSON and in any future storage.
  final String id;

  /// Whether a record in this state may be released.
  ///
  /// Only [verified] may. Every other state — including [pendingReview] —
  /// fails closed.
  bool get isReleaseReady => this == ContentStatus.verified;

  /// The status whose [id] is [id], or null when nothing matches.
  static ContentStatus? fromId(String id) {
    for (final status in values) {
      if (status.id == id) return status;
    }
    return null;
  }
}

/// The evidence that a human reviewed a record's text and attribution.
///
/// This records **who looked, when, and any note**. It is not, and cannot be,
/// proof that the content is authentic — the lab verifies nothing about the
/// reviewer's competence or the reference's correctness. It only makes the
/// claim explicit, attributable and auditable.
class ContentReview {
  /// Creates review evidence.
  const ContentReview({
    required this.reviewer,
    required this.reviewedAt,
    this.note,
  });

  /// Who performed the review.
  final String reviewer;

  /// When the review happened.
  final DateTime reviewedAt;

  /// An optional note about the decision.
  final String? note;

  /// Whether the evidence is complete enough to support a `verified` status.
  ///
  /// A blank reviewer fails closed: "reviewed by nobody" is not a review. The
  /// lab does not attempt to judge whether the named reviewer exists or is
  /// qualified — that is a process control, not a code control.
  bool get isComplete => reviewer.trim().isNotEmpty;

  @override
  bool operator ==(Object other) =>
      other is ContentReview &&
      other.reviewer == reviewer &&
      other.reviewedAt == reviewedAt &&
      other.note == note;

  @override
  int get hashCode => Object.hash(reviewer, reviewedAt, note);

  @override
  String toString() => 'ContentReview($reviewer, $reviewedAt)';
}

/// The allowed moves between content states.
///
/// A transition is a policy decision, not a formatting detail: `draft` may be
/// submitted for review, a review may approve or reject, and an approval may be
/// revoked — but nothing jumps straight from scaffolding to `verified`.
class ContentLifecycle {
  const ContentLifecycle._();

  static const Map<ContentStatus, Set<ContentStatus>> _allowed = {
    ContentStatus.draft: {ContentStatus.draft, ContentStatus.pendingReview},
    ContentStatus.placeholder: {ContentStatus.placeholder, ContentStatus.draft},
    ContentStatus.pendingReview: {
      ContentStatus.pendingReview,
      ContentStatus.verified,
      ContentStatus.rejected,
    },
    ContentStatus.verified: {ContentStatus.verified, ContentStatus.rejected},
    ContentStatus.rejected: {ContentStatus.rejected, ContentStatus.draft},
  };

  /// Whether moving from [from] to [to] is allowed.
  ///
  /// A move to the same state is always allowed (a no-op).
  static bool canTransition(ContentStatus from, ContentStatus to) =>
      _allowed[from]?.contains(to) ?? false;
}

/// Raised when a lifecycle move is not allowed, or its evidence is missing.
class ContentTransitionException implements Exception {
  /// Creates an exception carrying a human-readable [message].
  const ContentTransitionException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'ContentTransitionException: $message';
}
