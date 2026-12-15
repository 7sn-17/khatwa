import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/content_status.dart';
import 'package:khatwa/features/azkar_lab/domain/source_reference.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr_schedule.dart';

/// One remembrance entry.
///
/// The model is deliberately content-free: an entry carries the *shape* of a
/// future remembrance — its text, how many times it is said, its citation and
/// its review state — and never invents any content. [status] is required, so
/// an author must state where a record stands, and the release validator
/// refuses anything that is not `verified` with complete review evidence.
class Zikr {
  /// Creates an entry.
  const Zikr({
    required this.id,
    required this.category,
    required this.text,
    required this.repeatCount,
    required this.status,
    this.reference,
    this.review,
    this.title,
    this.order = 0,
    this.schedule,
  });

  /// Stable identifier; unique across the whole collection.
  final String id;

  /// Which bucket the entry belongs to.
  final AzkarCategory category;

  /// The remembrance text.
  final String text;

  /// How many times it is said. Always positive.
  final int repeatCount;

  /// Where the record stands in the review lifecycle.
  final ContentStatus status;

  /// The structured citation, as supplied by the content owner. Null means
  /// none was supplied — the release validator fails closed on it.
  final SourceReference? reference;

  /// The evidence of the review that produced [status], when there is one.
  final ContentReview? review;

  /// An optional short heading above [text].
  final String? title;

  /// Sort position within [category]; lower comes first. Equal values are
  /// allowed and resolved by [id] (see `compareZikrWithinCategory`).
  final int order;

  /// An optional reminder schedule — modelled only, never scheduled here.
  final ZikrSchedule? schedule;

  /// A copy with the given *content* fields replaced.
  ///
  /// A null argument means "keep the current value", so this helper cannot
  /// clear an optional field. It deliberately cannot change [status] or
  /// [review]: a record's lifecycle moves only through [transitionTo], which
  /// enforces the allowed transitions and the review evidence. Edits that must
  /// clear an optional field construct a new [Zikr] directly — an explicit act,
  /// not an accidental omission.
  Zikr copyWith({
    String? id,
    AzkarCategory? category,
    String? text,
    int? repeatCount,
    SourceReference? reference,
    String? title,
    int? order,
    ZikrSchedule? schedule,
  }) => Zikr(
    id: id ?? this.id,
    category: category ?? this.category,
    text: text ?? this.text,
    repeatCount: repeatCount ?? this.repeatCount,
    status: status,
    reference: reference ?? this.reference,
    review: review,
    title: title ?? this.title,
    order: order ?? this.order,
    schedule: schedule ?? this.schedule,
  );

  /// Moves the record to [next], enforcing both the lifecycle and the review
  /// evidence.
  ///
  /// Throws [ContentTransitionException] when the move is not allowed, or when
  /// [next] is `verified` and no complete [ContentReview] is supplied (or
  /// already present). This is the *only* way the model offers to reach
  /// `verified`, and it refuses to do so without attributable evidence.
  Zikr transitionTo(ContentStatus next, {ContentReview? review}) {
    if (!ContentLifecycle.canTransition(status, next)) {
      throw ContentTransitionException(
        'cannot move from "${status.id}" to "${next.id}"',
      );
    }
    final effectiveReview = review ?? this.review;
    if (next == ContentStatus.verified &&
        (effectiveReview == null || !effectiveReview.isComplete)) {
      throw const ContentTransitionException(
        'verification requires complete review evidence',
      );
    }
    return Zikr(
      id: id,
      category: category,
      text: text,
      repeatCount: repeatCount,
      status: next,
      reference: reference,
      review: effectiveReview,
      title: title,
      order: order,
      schedule: schedule,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is Zikr &&
      other.id == id &&
      other.category == category &&
      other.text == text &&
      other.repeatCount == repeatCount &&
      other.status == status &&
      other.reference == reference &&
      other.review == review &&
      other.title == title &&
      other.order == order &&
      other.schedule == schedule;

  @override
  int get hashCode => Object.hash(
    id,
    category,
    text,
    repeatCount,
    status,
    reference,
    review,
    title,
    order,
    schedule,
  );

  @override
  String toString() => 'Zikr($id, ${category.id}, ${status.id})';
}
