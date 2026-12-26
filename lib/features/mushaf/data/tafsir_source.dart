/// One tafsir book that ships inside the app.
///
/// The books are bundled — not fetched — so a member reads the explanation of
/// an ayah with no connection at all, exactly as the printed mushaf is
/// bundled. The registry is **data**: the reader's sheet builds its picker from
/// the manifest, so adding a third book is a new folder, a new manifest entry
/// and nothing else.
library;

/// One bundled tafsir book, with the attribution its publisher is due.
class TafsirSource {
  /// Creates a source.
  const TafsirSource({
    required this.id,
    required this.name,
    required this.nameEn,
    required this.publisher,
    required this.publisherEn,
    required this.edition,
    required this.editionEn,
    required this.ayahCount,
    required this.isDefault,
    this.shortName = '',
    this.shortNameEn = '',
  });

  /// Reads one source from the bundled registry.
  factory TafsirSource.fromJson(Map<String, Object?> json) => TafsirSource(
    id: json['id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    nameEn: json['nameEn'] as String? ?? '',
    publisher: json['publisher'] as String? ?? '',
    publisherEn: json['publisherEn'] as String? ?? '',
    edition: json['edition'] as String? ?? '',
    editionEn: json['editionEn'] as String? ?? '',
    ayahCount: (json['ayahCount'] as num?)?.toInt() ?? 0,
    isDefault: json['default'] == true,
    shortName: json['shortName'] as String? ?? '',
    shortNameEn: json['shortNameEn'] as String? ?? '',
  );

  /// The stable id, and the folder the book's files live in.
  final String id;

  /// The book's own name, as its publisher writes it.
  final String name;

  /// The book's name for a non-Arabic interface.
  final String nameEn;

  /// The publisher, named as the source requires.
  final String publisher;

  /// The publisher for a non-Arabic interface.
  final String publisherEn;

  /// The edition on the phone — «إصدار ١.٠.٠», or the snapshot date when the
  /// publisher issues no version.
  final String edition;

  /// The edition for a non-Arabic interface.
  final String editionEn;

  /// How many ayahs the book explains — the whole Quran, when it is complete.
  final int ayahCount;

  /// Whether this is the book the sheet opens with.
  final bool isDefault;

  /// A short selector label (e.g. «الميسّر»), falling back to [name].
  final String shortName;

  /// The short label for a non-Arabic interface.
  final String shortNameEn;

  /// The name to show in an interface of [arabic], falling back when a
  /// translation is missing rather than showing nothing.
  String nameFor({required bool arabic}) =>
      arabic || nameEn.isEmpty ? name : nameEn;

  /// The short name for the selector capsule, falling back to [nameFor].
  String shortNameFor({required bool arabic}) {
    if (arabic) return shortName.isEmpty ? name : shortName;
    if (shortNameEn.isNotEmpty) return shortNameEn;
    return nameEn.isEmpty ? (shortName.isEmpty ? name : shortName) : nameEn;
  }

  /// The publisher to show in an interface of [arabic].
  String publisherFor({required bool arabic}) =>
      arabic || publisherEn.isEmpty ? publisher : publisherEn;

  /// The edition to show in an interface of [arabic].
  String editionFor({required bool arabic}) =>
      arabic || editionEn.isEmpty ? edition : editionEn;
}

/// The bundled registry of tafsir books.
class TafsirManifest {
  /// Creates a manifest (tests build them directly).
  const TafsirManifest({
    required this.sources,
    this.attribution = 'QuranEnc.com',
  });

  /// Reads the registry from its bundled JSON.
  factory TafsirManifest.fromJson(Map<String, Object?> json) {
    final raw = json['sources'] as List<Object?>? ?? const <Object?>[];
    return TafsirManifest(
      sources: <TafsirSource>[
        for (final source in raw)
          TafsirSource.fromJson(source! as Map<String, Object?>),
      ],
      attribution: json['attribution'] as String? ?? 'QuranEnc.com',
    );
  }

  /// The books, in the order the picker shows them.
  final List<TafsirSource> sources;

  /// Where the text was published, named as the source requires.
  final String attribution;

  /// The book the sheet opens with: the registry's default, or the first.
  TafsirSource? get defaultSource {
    for (final source in sources) {
      if (source.isDefault) return source;
    }
    return sources.isEmpty ? null : sources.first;
  }

  /// The book with [id], or null.
  TafsirSource? byId(String id) {
    for (final source in sources) {
      if (source.id == id) return source;
    }
    return null;
  }
}
