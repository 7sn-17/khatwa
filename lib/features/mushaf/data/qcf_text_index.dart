import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';

/// Diacritics, Quranic marks and the tatweel, which a search never means.
const String _marksPattern =
    '[\u0610-\u061a\u064b-\u065f\u0670\u0640\u06d6-\u06ed\u08d3-\u08ff]';

final RegExp _marks = RegExp(_marksPattern);
final RegExp _spaces = RegExp(r'\s+');

/// Normalises Arabic for a search: no diacritics, no hamza forms, no ta'
/// marbuta or alef maqsura differences, one space between words.
///
/// The pack carries the Uthmani text with its diacritics intact (that is what
/// is copied and shared), so the *query* and the index are both folded here and
/// the member may type `الله` and find `ٱللَّهِ`.
String normalizeArabicForSearch(String input) => input
    .replaceAll(_marks, '')
    .replaceAll('أ', 'ا')
    .replaceAll('إ', 'ا')
    .replaceAll('آ', 'ا')
    .replaceAll('ٱ', 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll(_spaces, ' ')
    .trim();

/// One ayah of the Quran, with the text the member reads and the folded form
/// the search matches.
class QcfAyah {
  /// Creates an ayah.
  QcfAyah({required this.location, required this.text, required this.page});

  /// `surah:ayah`, e.g. `2:255`.
  final String location;

  /// The plain Uthmani text, diacritics and all.
  final String text;

  /// The page the ayah's first word is printed on.
  final int page;

  /// The surah number.
  int get surah => int.parse(location.split(':').first);

  /// The ayah number inside its surah.
  int get ayah => int.parse(location.split(':').last);

  /// The folded form the search matches (see [normalizeArabicForSearch]),
  /// folded once and kept: the index holds ~6,200 of these.
  late final String normalized = normalizeArabicForSearch(text);
}

/// Every ayah's plain text, assembled from the bundled layout pack.
///
/// The pack *is* the index: a page file already carries the plain `text` of
/// every word it prints, so the whole Quran costs one pass over the 604 bundled
/// pages — no server, no new table and no second copy of the text in the APK.
/// It is built once per process and kept; an ayah whose words are split across
/// two printed pages is joined here, so a hit is never a fragment.
class QcfTextIndex {
  /// Creates an index over [data].
  QcfTextIndex(this.data);

  /// The pack the text is read from.
  final QcfData data;

  List<QcfAyah>? _ayahs;

  /// The whole Quran in printed order, building the index on first use.
  Future<List<QcfAyah>> ensure() async {
    final cached = _ayahs;
    if (cached != null) return cached;
    final buffers = <String, StringBuffer>{};
    final pages = <String, int>{};
    for (var page = 1; page <= kQcfPageCount; page++) {
      final parsed = await data.page(page);
      for (final line in parsed.lines) {
        for (final word in line.words) {
          if (word.isVerseEnd) continue;
          final existing = buffers[word.location];
          if (existing == null) {
            buffers[word.location] = StringBuffer(word.text);
            pages[word.location] = page;
          } else {
            existing.write(' ${word.text}');
          }
        }
      }
    }
    final ayahs = <QcfAyah>[
      for (final entry in buffers.entries)
        QcfAyah(
          location: entry.key,
          text: entry.value.toString(),
          page: pages[entry.key] ?? 1,
        ),
    ];
    _ayahs = ayahs;
    return ayahs;
  }

  /// The ayahs whose text contains [query], up to [limit] of them.
  ///
  /// A query shorter than two letters is never searched: one letter matches
  /// thousands of ayahs and is the repo's own rule against a lone character.
  Future<List<QcfAyah>> search(String query, {int limit = 40}) async {
    final needle = normalizeArabicForSearch(query);
    if (needle.length < 2) return const <QcfAyah>[];
    final ayahs = await ensure();
    final hits = <QcfAyah>[];
    for (final ayah in ayahs) {
      if (ayah.normalized.contains(needle)) {
        hits.add(ayah);
        if (hits.length >= limit) break;
      }
    }
    return hits;
  }
}
