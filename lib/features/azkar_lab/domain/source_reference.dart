/// A structured, human-reviewable citation for an Azkar entry.
///
/// The lab validates the **shape** of a citation — that it names a collection,
/// that it carries a precise anchor, that any URL is https — and nothing about
/// its truth. **Syntactic validity is not proof of authenticity**: only a human
/// review (see `ContentReview`) can approve content, and only the content owner
/// can confirm that the citation is correct.
///
/// The free-form fields are deliberately unconstrained. A reference is stored
/// and shown **exactly as the content owner supplied it**; the lab never
/// reformats a citation, so a legitimate Quranic, hadith or book reference can
/// never be rejected for not matching an invented pattern.
library;

/// The broad kind of source a citation points at.
enum SourceKind {
  /// A verse of the Quran.
  quran('quran'),

  /// A hadith, with its collection and number/location.
  hadith('hadith'),

  /// A book other than a hadith collection.
  book('book'),

  /// Anything else the owner wants to attribute, kept for completeness.
  other('other');

  SourceKind(this.id);

  /// Stable identifier, used in JSON.
  final String id;

  /// The kind whose [id] is [id], or null when nothing matches.
  static SourceKind? fromId(String id) {
    for (final kind in values) {
      if (kind.id == id) return kind;
    }
    return null;
  }
}

/// One citation, as supplied by the content owner.
///
/// [collection] and one of [location] / [attribution] are the minimum the
/// validator asks for; the rest are optional enrichment. Nothing here is a
/// pattern match — the fields are free text so that a correct citation is
/// never excluded by an over-specific format.
class SourceReference {
  /// Creates a citation.
  const SourceReference({
    required this.kind,
    required this.collection,
    this.location,
    this.attribution,
    this.author,
    this.edition,
    this.url,
  });

  /// What kind of source this is.
  final SourceKind kind;

  /// The collection, book or surah the citation names (free text).
  final String collection;

  /// The precise anchor — a surah and ayah, a hadith number, a page — free
  /// text, exactly as the owner wrote it.
  final String? location;

  /// The owner's exact citation wording, preserved untouched and shown as-is.
  ///
  /// Use this when splitting a citation into fields would alter it.
  final String? attribution;

  /// The author or compiler, where applicable.
  final String? author;

  /// The edition or publisher, where relevant.
  final String? edition;

  /// A verified reference URL, when one is available (https only).
  final String? url;

  /// Whether a precise anchor was supplied (a location or the verbatim text).
  bool get hasAnchor =>
      (location?.trim().isNotEmpty ?? false) ||
      (attribution?.trim().isNotEmpty ?? false);

  /// Whether a URL was supplied and is a usable https address.
  bool get hasUsableUrl {
    final value = url?.trim();
    if (value == null || value.isEmpty) return false;
    final parsed = Uri.tryParse(value);
    return parsed != null && parsed.scheme == 'https' && parsed.host.isNotEmpty;
  }

  @override
  bool operator ==(Object other) =>
      other is SourceReference &&
      other.kind == kind &&
      other.collection == collection &&
      other.location == location &&
      other.attribution == attribution &&
      other.author == author &&
      other.edition == edition &&
      other.url == url;

  @override
  int get hashCode => Object.hash(
    kind,
    collection,
    location,
    attribution,
    author,
    edition,
    url,
  );

  @override
  String toString() => 'SourceReference(${kind.id}, $collection)';
}
