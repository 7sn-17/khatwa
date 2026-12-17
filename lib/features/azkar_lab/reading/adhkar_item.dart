/// The reading screen's content model.
///
/// The model is deliberately content-neutral: the lab ships **preview** data
/// only, so [AdhkarItem.verified] is `false` everywhere until an approved,
/// reviewed source replaces it. Nothing here decides authenticity; it records
/// the claim, so a screen can never present unverified text as checked.
library;

/// Whether an entry is Qur'anic text or a supplication/remembrance.
enum AdhkarItemType {
  /// A verse of the Qur'an.
  quran('quran'),

  /// A prophetic supplication or a remembrance.
  dua('dua');

  const AdhkarItemType(this.id);

  /// Stable identifier, used whenever this model is written down.
  final String id;
}

/// One remembrance shown by the reading screen.
class AdhkarItem {
  /// Creates a remembrance.
  ///
  /// [repeat] is the number of times it is said; it is at least one.
  const AdhkarItem({
    required this.id,
    required this.collectionId,
    required this.text,
    required this.repeat,
    this.type = AdhkarItemType.dua,
    this.source,
    this.reference,
    this.grading,
    this.verified = false,
    this.chapter,
    this.notes,
  }) : assert(repeat >= 1, 'a remembrance repeats at least once');

  /// A stable, lowercase identifier.
  final String id;

  /// The collection this entry belongs to.
  final String collectionId;

  /// The full Arabic text, exactly as the source supplies it.
  final String text;

  /// How many times it is said.
  final int repeat;

  /// Whether the text is Qur'anic or a supplication.
  final AdhkarItemType type;

  /// The book or collection the entry comes from, when known.
  final String? source;

  /// The precise anchor (a surah and ayah, a hadith number, a page).
  final String? reference;

  /// The hadith grading, only when it has been verified.
  final String? grading;

  /// Whether a named reviewer approved the text and its attribution.
  final bool verified;

  /// The book's own chapter title and number, when known.
  final String? chapter;

  /// A note for an uncertain entry; never used to hide one.
  final String? notes;

  /// The count the screen starts from.
  int get initialRemaining => repeat;
}

/// A named group of remembrances.
class AdhkarCollection {
  /// Creates a collection.
  const AdhkarCollection({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.items,
  });

  /// A stable, lowercase identifier.
  final String id;

  /// The collection's title, in Arabic.
  final String title;

  /// A short supporting line.
  final String subtitle;

  /// The entries, in reading order.
  final List<AdhkarItem> items;
}
