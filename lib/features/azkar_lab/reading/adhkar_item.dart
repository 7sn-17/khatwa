/// Immutable description of one dhikr. Live state (remaining count)
/// is kept by the screen, not by the model.
class AdhkarItem {
  const AdhkarItem({
    required this.id,
    required this.text,
    required this.repeat,
    this.initialRemaining,
    this.collectionId,
    this.source,
    this.reference,
    this.grading,
    this.verified = false,
  }) : assert(repeat > 0, 'repeat must be at least one');

  final String id;
  final String text;
  final int repeat;

  /// Preview only: start partially/fully done. Null = untouched (== repeat).
  final int? initialRemaining;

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
  ///
  /// The preview data is `false` everywhere: nothing here is authenticated.
  final bool verified;

  int get startRemaining => (initialRemaining ?? repeat).clamp(0, repeat);
}

/// A named group of remembrances (the lab's collection switcher).
class AdhkarCollection {
  const AdhkarCollection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.items,
  });

  final String id;
  final String title;
  final String subtitle;
  final List<AdhkarItem> items;
}
