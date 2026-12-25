/// Immutable description of one dhikr. Live state (the tap count) is kept by
/// the screen, not by the model.
class AdhkarItem {
  const AdhkarItem({
    required this.id,
    required this.text,
    required this.repeat,
    this.prefix,
    this.note,
    this.category,
    this.collectionId,
    this.source,
    this.reference,
    this.grading,
    this.verified = false,
  }) : assert(repeat > 0, 'repeat must be at least one');

  final String id;
  final String text;

  /// A short opening line shown above the dhikr (e.g. «أعوذ بالله من الشيطان
  /// الرجيم» or «بسم الله الرحمن الرحيم»), when the source gives one.
  final String? prefix;

  /// A virtue/guidance note shown under the dhikr, when the source gives one.
  final String? note;

  /// The supplication category key for items in the duas collection.
  final String? category;

  /// How many taps complete this dhikr. The reading screen starts at **0**
  /// for every item; the counter is never seeded from this value.
  final int repeat;

  /// The collection this entry belongs to (Phase A9).
  final String? collectionId;

  /// The source book/collection, when one is known (Phase A9).
  final String? source;

  /// The precise anchor — a surah and ayah, a hadith number, a page — when
  /// one is known (Phase A9).
  final String? reference;

  /// The hadith grading, only when it has been verified (Phase A9).
  final String? grading;

  /// Whether a named reviewer approved the text and its attribution.
  final bool verified;
}
