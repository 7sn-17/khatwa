import 'package:khatwa/features/azkar_lab/domain/azkar_category.dart';
import 'package:khatwa/features/azkar_lab/domain/zikr_schedule.dart';

/// One remembrance entry.
///
/// The model is deliberately content-free: an entry carries the *shape* of a
/// future remembrance — its text, how many times it is said, and where it
/// comes from — and never invents any. [isPlaceholder] is always required, so
/// an author must state whether a record is real or scaffolding; the content
/// validator then refuses any placeholder when a collection is checked for
/// release.
class Zikr {
  /// Creates an entry.
  const Zikr({
    required this.id,
    required this.category,
    required this.text,
    required this.repeatCount,
    required this.source,
    required this.isPlaceholder,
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

  /// Where the text comes from — a surah and ayah, a hadith reference, a book.
  /// Required, so an entry can never be published with no attribution.
  final String source;

  /// True while the entry is scaffolding rather than verified content.
  final bool isPlaceholder;

  /// An optional short heading above [text].
  final String? title;

  /// Sort position within [category]; lower comes first.
  final int order;

  /// An optional reminder schedule — modelled only, never scheduled here.
  final ZikrSchedule? schedule;
}
