import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';

/// Diacritics, Quranic marks and the tatweel, which a search never means.
const String _marksPattern =
    '[\u0610-\u061a\u064b-\u065f\u0670\u0640\u06d6-\u06ed\u08d3-\u08ff]';

const String _arabicIndicDigits = '٠١٢٣٤٥٦٧٨٩';
const String _extendedArabicIndicDigits = '۰۱۲۳۴۵۶۷۸۹';
const String _latinDigits = '0123456789';

final RegExp _marks = RegExp(_marksPattern);
final RegExp _spaces = RegExp(r'\s+');

/// Arabic-Indic and Persian digits read as the Latin ones, so `٢٥٥` and `255`
/// are the same query — which is what lets a member write an āyah reference
/// («البقرة ٢٥٥») on an Arabic keyboard at all.
String _foldDigits(String input) {
  final out = StringBuffer();
  for (final rune in input.runes) {
    final character = String.fromCharCode(rune);
    var index = _arabicIndicDigits.indexOf(character);
    if (index < 0) index = _extendedArabicIndicDigits.indexOf(character);
    out.write(index < 0 ? character : _latinDigits[index]);
  }
  return out.toString();
}

/// Normalises Arabic for a search: no diacritics, no hamza forms, no ta'
/// marbuta or alef maqsura differences, digits read as one set, Latin in one
/// case, one space between words.
///
/// The pack carries the Uthmani text with its diacritics intact (that is what
/// is copied and shared), so the *query* and the index are both folded here and
/// the member may type `الله`, `ألله` or `اللّه` and find `ٱللَّهِ`, `الله` or
/// `اللّٰه` — and `٢:٢٥٥`, `2:255` or `2 : ٢٥٥` and mean one āyah. Latin is
/// folded too, so a reference typed in any case is the same reference.
String normalizeArabicForSearch(String input) => _foldDigits(
  input
      .replaceAll(_marks, '')
      .replaceAll('أ', 'ا')
      .replaceAll('إ', 'ا')
      .replaceAll('آ', 'ا')
      .replaceAll('ٱ', 'ا')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      // A standalone hamza is a carrier-less hamza: «قرآن» and «قران» are
      // the same word to a searching member, so it is dropped rather than
      // kept as a character nothing else has.
      .replaceAll('ء', '')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .toLowerCase(),
).replaceAll(_spaces, ' ').trim();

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
  Map<int, List<String>>? _pageLocations;

  /// The whole Quran in printed order, building the index on first use.
  Future<List<QcfAyah>> ensure() async {
    final cached = _ayahs;
    if (cached != null) return cached;
    final buffers = <String, StringBuffer>{};
    final pages = <String, int>{};
    final pageLocations = <int, List<String>>{};
    for (var page = 1; page <= kQcfPageCount; page++) {
      final parsed = await data.page(page);
      final seenOnPage = <String>{};
      final locationsOnPage = <String>[];
      for (final line in parsed.lines) {
        for (final word in line.words) {
          if (word.isVerseEnd) continue;
          if (seenOnPage.add(word.location)) {
            locationsOnPage.add(word.location);
          }
          final existing = buffers[word.location];
          if (existing == null) {
            buffers[word.location] = StringBuffer(word.text);
            pages[word.location] = page;
          } else {
            existing.write(' ${word.text}');
          }
        }
      }
      pageLocations[page] = locationsOnPage;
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
    _pageLocations = pageLocations;
    return ayahs;
  }

  /// Every ayah location whose words are printed on [page], in page order.
  ///
  /// Builds the index on first use (the same pass as [ensure]); pages with a
  /// split ayah keep the ayah on every page that prints part of it.
  Future<List<String>> locationsOnPage(int page) async {
    await ensure();
    return _pageLocations?[page] ?? const <String>[];
  }

  /// All page-to-locations lists, built once with the index.
  Future<Map<int, List<String>>> pageLocations() async {
    await ensure();
    return _pageLocations ?? const <int, List<String>>{};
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

  /// The ayah at [location] (`surah:ayah`), or null when there is none.
  ///
  /// This is what an explicit reference needs («البقرة ٢٥٥»): only the printed
  /// index knows which page an ayah falls on, so the reference is resolved
  /// through it rather than guessed from a table.
  Future<QcfAyah?> byLocation(String location) async {
    final ayahs = await ensure();
    for (final ayah in ayahs) {
      if (ayah.location == location) return ayah;
    }
    return null;
  }
}
