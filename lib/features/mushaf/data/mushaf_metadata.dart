import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';

/// One surah's navigation metadata.
///
/// Number, first page and ayah count only: the **name** is an i18n string and
/// lives with every other display string in `lib/l10n/*.arb` (`mushaf*` keys),
/// so the table stays language-neutral. `startPage` is the first page of the
/// printed Madani mushaf that carries the surah's first ayah — the same
/// pagination the page images use.
class MushafSurah {
  /// Creates a surah entry.
  const MushafSurah({
    required this.number,
    required this.startPage,
    required this.ayahCount,
  });

  /// The surah number, 1..114.
  final int number;

  /// The page its first ayah is printed on, 1..604.
  final int startPage;

  /// How many ayahs it has.
  final int ayahCount;
}

/// One juz's navigation metadata.
class MushafJuz {
  /// Creates a juz entry.
  const MushafJuz({required this.number, required this.startPage});

  /// The juz number, 1..30.
  final int number;

  /// The page its first ayah is printed on, 1..604.
  final int startPage;
}

/// The number of pages of the Madani mushaf, i.e. the number of page images.
///
/// Deliberately the same value the rest of the app clamps with; see
/// [AppConstants.totalMushafPages].
const int kMushafPageCount = AppConstants.totalMushafPages;

/// The 114 surahs, in mushaf order.
///
/// Embedded in code on purpose: the metadata is a few hundred bytes of
/// constants, it never changes, and it must be readable offline on the first
/// launch — so it is never fetched from a server.
const List<MushafSurah> kMushafSurahs = <MushafSurah>[
  MushafSurah(number: 1, startPage: 1, ayahCount: 7),
  MushafSurah(number: 2, startPage: 2, ayahCount: 286),
  MushafSurah(number: 3, startPage: 50, ayahCount: 200),
  MushafSurah(number: 4, startPage: 77, ayahCount: 176),
  MushafSurah(number: 5, startPage: 106, ayahCount: 120),
  MushafSurah(number: 6, startPage: 128, ayahCount: 165),
  MushafSurah(number: 7, startPage: 151, ayahCount: 206),
  MushafSurah(number: 8, startPage: 177, ayahCount: 75),
  MushafSurah(number: 9, startPage: 187, ayahCount: 129),
  MushafSurah(number: 10, startPage: 208, ayahCount: 109),
  MushafSurah(number: 11, startPage: 221, ayahCount: 123),
  MushafSurah(number: 12, startPage: 235, ayahCount: 111),
  MushafSurah(number: 13, startPage: 249, ayahCount: 43),
  MushafSurah(number: 14, startPage: 255, ayahCount: 52),
  MushafSurah(number: 15, startPage: 262, ayahCount: 99),
  MushafSurah(number: 16, startPage: 267, ayahCount: 128),
  MushafSurah(number: 17, startPage: 282, ayahCount: 111),
  MushafSurah(number: 18, startPage: 293, ayahCount: 110),
  MushafSurah(number: 19, startPage: 305, ayahCount: 98),
  MushafSurah(number: 20, startPage: 312, ayahCount: 135),
  MushafSurah(number: 21, startPage: 322, ayahCount: 112),
  MushafSurah(number: 22, startPage: 332, ayahCount: 78),
  MushafSurah(number: 23, startPage: 342, ayahCount: 118),
  MushafSurah(number: 24, startPage: 350, ayahCount: 64),
  MushafSurah(number: 25, startPage: 359, ayahCount: 77),
  MushafSurah(number: 26, startPage: 367, ayahCount: 227),
  MushafSurah(number: 27, startPage: 377, ayahCount: 93),
  MushafSurah(number: 28, startPage: 385, ayahCount: 88),
  MushafSurah(number: 29, startPage: 396, ayahCount: 69),
  MushafSurah(number: 30, startPage: 404, ayahCount: 60),
  MushafSurah(number: 31, startPage: 411, ayahCount: 34),
  MushafSurah(number: 32, startPage: 415, ayahCount: 30),
  MushafSurah(number: 33, startPage: 418, ayahCount: 73),
  MushafSurah(number: 34, startPage: 428, ayahCount: 54),
  MushafSurah(number: 35, startPage: 434, ayahCount: 45),
  MushafSurah(number: 36, startPage: 440, ayahCount: 83),
  MushafSurah(number: 37, startPage: 446, ayahCount: 182),
  MushafSurah(number: 38, startPage: 453, ayahCount: 88),
  MushafSurah(number: 39, startPage: 458, ayahCount: 75),
  MushafSurah(number: 40, startPage: 467, ayahCount: 85),
  MushafSurah(number: 41, startPage: 477, ayahCount: 54),
  MushafSurah(number: 42, startPage: 483, ayahCount: 53),
  MushafSurah(number: 43, startPage: 489, ayahCount: 89),
  MushafSurah(number: 44, startPage: 496, ayahCount: 59),
  MushafSurah(number: 45, startPage: 499, ayahCount: 37),
  MushafSurah(number: 46, startPage: 502, ayahCount: 35),
  MushafSurah(number: 47, startPage: 507, ayahCount: 38),
  MushafSurah(number: 48, startPage: 511, ayahCount: 29),
  MushafSurah(number: 49, startPage: 515, ayahCount: 18),
  MushafSurah(number: 50, startPage: 518, ayahCount: 45),
  MushafSurah(number: 51, startPage: 520, ayahCount: 60),
  MushafSurah(number: 52, startPage: 523, ayahCount: 49),
  MushafSurah(number: 53, startPage: 526, ayahCount: 62),
  MushafSurah(number: 54, startPage: 528, ayahCount: 55),
  MushafSurah(number: 55, startPage: 531, ayahCount: 78),
  MushafSurah(number: 56, startPage: 534, ayahCount: 96),
  MushafSurah(number: 57, startPage: 537, ayahCount: 29),
  MushafSurah(number: 58, startPage: 542, ayahCount: 22),
  MushafSurah(number: 59, startPage: 545, ayahCount: 24),
  MushafSurah(number: 60, startPage: 549, ayahCount: 13),
  MushafSurah(number: 61, startPage: 551, ayahCount: 14),
  MushafSurah(number: 62, startPage: 553, ayahCount: 11),
  MushafSurah(number: 63, startPage: 554, ayahCount: 11),
  MushafSurah(number: 64, startPage: 556, ayahCount: 18),
  MushafSurah(number: 65, startPage: 558, ayahCount: 12),
  MushafSurah(number: 66, startPage: 560, ayahCount: 12),
  MushafSurah(number: 67, startPage: 562, ayahCount: 30),
  MushafSurah(number: 68, startPage: 564, ayahCount: 52),
  MushafSurah(number: 69, startPage: 566, ayahCount: 52),
  MushafSurah(number: 70, startPage: 568, ayahCount: 44),
  MushafSurah(number: 71, startPage: 570, ayahCount: 28),
  MushafSurah(number: 72, startPage: 572, ayahCount: 28),
  MushafSurah(number: 73, startPage: 574, ayahCount: 20),
  MushafSurah(number: 74, startPage: 575, ayahCount: 56),
  MushafSurah(number: 75, startPage: 577, ayahCount: 40),
  MushafSurah(number: 76, startPage: 578, ayahCount: 31),
  MushafSurah(number: 77, startPage: 580, ayahCount: 50),
  MushafSurah(number: 78, startPage: 582, ayahCount: 40),
  MushafSurah(number: 79, startPage: 583, ayahCount: 46),
  MushafSurah(number: 80, startPage: 585, ayahCount: 42),
  MushafSurah(number: 81, startPage: 586, ayahCount: 29),
  MushafSurah(number: 82, startPage: 587, ayahCount: 19),
  MushafSurah(number: 83, startPage: 587, ayahCount: 36),
  MushafSurah(number: 84, startPage: 589, ayahCount: 25),
  MushafSurah(number: 85, startPage: 590, ayahCount: 22),
  MushafSurah(number: 86, startPage: 591, ayahCount: 17),
  MushafSurah(number: 87, startPage: 591, ayahCount: 19),
  MushafSurah(number: 88, startPage: 592, ayahCount: 26),
  MushafSurah(number: 89, startPage: 593, ayahCount: 30),
  MushafSurah(number: 90, startPage: 594, ayahCount: 20),
  MushafSurah(number: 91, startPage: 595, ayahCount: 15),
  MushafSurah(number: 92, startPage: 595, ayahCount: 21),
  MushafSurah(number: 93, startPage: 596, ayahCount: 11),
  MushafSurah(number: 94, startPage: 596, ayahCount: 8),
  MushafSurah(number: 95, startPage: 597, ayahCount: 8),
  MushafSurah(number: 96, startPage: 597, ayahCount: 19),
  MushafSurah(number: 97, startPage: 598, ayahCount: 5),
  MushafSurah(number: 98, startPage: 598, ayahCount: 8),
  MushafSurah(number: 99, startPage: 599, ayahCount: 8),
  MushafSurah(number: 100, startPage: 599, ayahCount: 11),
  MushafSurah(number: 101, startPage: 600, ayahCount: 11),
  MushafSurah(number: 102, startPage: 600, ayahCount: 8),
  MushafSurah(number: 103, startPage: 601, ayahCount: 3),
  MushafSurah(number: 104, startPage: 601, ayahCount: 9),
  MushafSurah(number: 105, startPage: 601, ayahCount: 5),
  MushafSurah(number: 106, startPage: 602, ayahCount: 4),
  MushafSurah(number: 107, startPage: 602, ayahCount: 7),
  MushafSurah(number: 108, startPage: 602, ayahCount: 3),
  MushafSurah(number: 109, startPage: 603, ayahCount: 6),
  MushafSurah(number: 110, startPage: 603, ayahCount: 3),
  MushafSurah(number: 111, startPage: 603, ayahCount: 5),
  MushafSurah(number: 112, startPage: 604, ayahCount: 4),
  MushafSurah(number: 113, startPage: 604, ayahCount: 5),
  MushafSurah(number: 114, startPage: 604, ayahCount: 6),
];

/// The 30 ajza', in mushaf order.
const List<MushafJuz> kMushafAjza = <MushafJuz>[
  MushafJuz(number: 1, startPage: 1),
  MushafJuz(number: 2, startPage: 22),
  MushafJuz(number: 3, startPage: 42),
  MushafJuz(number: 4, startPage: 62),
  MushafJuz(number: 5, startPage: 82),
  MushafJuz(number: 6, startPage: 102),
  MushafJuz(number: 7, startPage: 121),
  MushafJuz(number: 8, startPage: 142),
  MushafJuz(number: 9, startPage: 162),
  MushafJuz(number: 10, startPage: 182),
  MushafJuz(number: 11, startPage: 201),
  MushafJuz(number: 12, startPage: 222),
  MushafJuz(number: 13, startPage: 242),
  MushafJuz(number: 14, startPage: 262),
  MushafJuz(number: 15, startPage: 282),
  MushafJuz(number: 16, startPage: 302),
  MushafJuz(number: 17, startPage: 322),
  MushafJuz(number: 18, startPage: 342),
  MushafJuz(number: 19, startPage: 362),
  MushafJuz(number: 20, startPage: 382),
  MushafJuz(number: 21, startPage: 402),
  MushafJuz(number: 22, startPage: 422),
  MushafJuz(number: 23, startPage: 442),
  MushafJuz(number: 24, startPage: 462),
  MushafJuz(number: 25, startPage: 482),
  MushafJuz(number: 26, startPage: 502),
  MushafJuz(number: 27, startPage: 522),
  MushafJuz(number: 28, startPage: 542),
  MushafJuz(number: 29, startPage: 562),
  MushafJuz(number: 30, startPage: 582),
];

/// [page] clamped to a real page number.
int clampMushafPage(int page) => page.clamp(1, kMushafPageCount);

/// The surah whose first ayah is printed at or before [page] (1..114).
int mushafSurahOfPage(int page) => _lastStartingAt(
  page,
  kMushafSurahs.length,
  (index) => kMushafSurahs[index].startPage,
);

/// Every surah printed on [page], in mushaf order.
///
/// A page inside one surah answers with one name; a page where a surah ends and
/// another begins answers with both, and the mushaf's last page carries the
/// three short surahs that share it. The page-tile grid names them from here,
/// so it never reads a page file and never loads a font.
List<int> mushafSurahsOnPage(int page) {
  final target = clampMushafPage(page);
  final result = <int>[];
  for (var i = 0; i < kMushafSurahs.length; i++) {
    final start = kMushafSurahs[i].startPage;
    if (target < start) continue;
    // A surah whose first page this is belongs here — several short surahs can
    // start on one page (the last page carries three).
    if (target == start) {
      result.add(kMushafSurahs[i].number);
      continue;
    }
    // Otherwise it belongs here only while no later surah has begun, and the
    // boundary is the next page a surah *starts* on — not the next row in the
    // table, which may be another surah sharing this one's start page.
    if (target < _nextStartAfter(i)) result.add(kMushafSurahs[i].number);
  }
  return result;
}

/// The first page after [index] that a surah starts on, or one past the mushaf.
int _nextStartAfter(int index) {
  final start = kMushafSurahs[index].startPage;
  for (var i = index + 1; i < kMushafSurahs.length; i++) {
    if (kMushafSurahs[i].startPage > start) return kMushafSurahs[i].startPage;
  }
  return kMushafPageCount + 1;
}

/// The juz [page] falls in (1..30).
int mushafJuzOfPage(int page) => _lastStartingAt(
  page,
  kMushafAjza.length,
  (index) => kMushafAjza[index].startPage,
);

/// The metadata of [surah] (1..114).
MushafSurah mushafSurahOf(int surah) =>
    kMushafSurahs[clampSurahNumber(surah) - 1];

/// [surah] clamped to a real surah number.
int clampSurahNumber(int surah) => surah.clamp(1, kMushafSurahs.length);

/// Whether [query] names [surah] in the Mushaf tab's search: its **name**
/// contains it (folded, so diacritics and hamza forms do not matter), or the
/// query is the surah's own number, or a page printed inside it.
///
/// [names] is the 114 names in mushaf order, from the app's own localisation —
/// the table itself stays language-neutral. Pure, so the rule the tab searches
/// by can be tested without a screen around it.
bool mushafSurahMatches(int surah, String query, List<String> names) {
  final folded = normalizeArabicForSearch(query);
  if (folded.isEmpty) return true;
  if (surah < 1 || surah > kMushafSurahs.length) return false;
  if (surah <= names.length &&
      normalizeArabicForSearch(names[surah - 1]).contains(folded)) {
    return true;
  }
  final number = int.tryParse(folded);
  if (number == null) return false;
  if (number == surah) return true;
  final start = kMushafSurahs[surah - 1].startPage;
  final end = _nextStartAfter(surah - 1) - 1;
  return number >= start && number <= end;
}

/// The 1-based number of the entry [count] whose `startPage` is the last one
/// at or before [page]. Binary search: the tables are strictly ordered.
int _lastStartingAt(int page, int count, int Function(int index) startPage) {
  final target = clampMushafPage(page);
  var low = 0;
  var high = count - 1;
  var result = 1;
  while (low <= high) {
    final middle = (low + high) ~/ 2;
    if (startPage(middle) <= target) {
      result = middle + 1;
      low = middle + 1;
    } else {
      high = middle - 1;
    }
  }
  return result;
}

// ---------------------------------------------------------------------------
// One field, several kinds of question
// ---------------------------------------------------------------------------

/// What the Mushaf tab's one search field was asked for.
///
/// The field takes **several kinds** of answer (owner, 2026-12-17: «أريد البحث
/// عن آية يدعم عدّة أنواع»): a phrase of the text, a surah, one āyah by
/// reference, a juz, or a page. Deciding which is a pure function of what was
/// typed — [parseMushafQuery] — so it is tested without a screen, and the tab
/// and the reader can never disagree about what a query means.
sealed class MushafQuery {
  /// A sub-type of the tab's one query.
  const MushafQuery();
}

/// The āyah text to search for, already folded for the index.
final class MushafTextQuery extends MushafQuery {
  /// Creates a text query.
  const MushafTextQuery(this.terms);

  /// The folded terms.
  final String terms;
}

/// A surah to open (1..114).
final class MushafSurahQuery extends MushafQuery {
  /// Creates a surah query.
  const MushafSurahQuery(this.surah);

  /// The surah, 1..114.
  final int surah;
}

/// One āyah to open and highlight.
final class MushafAyahQuery extends MushafQuery {
  /// Creates an āyah query.
  const MushafAyahQuery(this.surah, this.ayah);

  /// The surah, 1..114.
  final int surah;

  /// The āyah inside its surah, 1..its count.
  final int ayah;

  /// `surah:ayah` — the form the pack and the index both use.
  String get location => '$surah:$ayah';
}

/// A juz to open (1..30).
final class MushafJuzQuery extends MushafQuery {
  /// Creates a juz query.
  const MushafJuzQuery(this.juz);

  /// The juz, 1..30.
  final int juz;

  /// The page that juz begins on.
  int get startPage => kMushafAjza[juz - 1].startPage;
}

/// A page to open (1..604).
final class MushafPageQuery extends MushafQuery {
  /// Creates a page query.
  const MushafPageQuery(this.page);

  /// The page, 1..604.
  final int page;
}

/// The words that name a kind of reference — in the folded form the query is
/// compared in, so «آية» folds to `ايه` and «الجزء» to `الجز`.
///
/// They are read before the connectors are dropped, so «الجزء ٣» is a juz and
/// never the word «جزء» followed by a stray number.
const Set<String> _juzWords = <String>{'جز', 'الجز'};

/// «صفحة ٣٠٠» and «ص ٣٠٠».
const Set<String> _pageWords = <String>{'صفحه', 'ص'};

/// Words a member may add around a reference and mean nothing by: «البقرة
/// آية ٢٥٥», «سورة البقرة», «آية ٢٥٥ من البقرة».
const Set<String> _referenceFillers = <String>{'ايه', 'سوره', 'من', 'رقم'};

/// Reads the tab's one field.
///
/// The most explicit form wins, so «البقرة:٢٥٥» is an āyah even though
/// «البقرة ٢» alone could look like a page; a keyword names a juz or a page;
/// a name (or a number) beside an āyah number is an āyah; a bare surah name or
/// number is the surah; a bare number above 114 can only be a page; and
/// anything else is text for the index.
///
/// Everything is compared **folded** ([normalizeArabicForSearch]): diacritics,
/// hamza forms, ta' marbuta and alef maqsura do not matter, Arabic-Indic and
/// Persian digits read as Latin ones, and Latin is one case. `٢:٢٥٥`, `2:255`
/// and `البقرة ٢٥٥` are therefore the same āyah.
MushafQuery parseMushafQuery(String raw, {required List<String> names}) {
  final folded = normalizeArabicForSearch(raw);
  if (folded.isEmpty) return const MushafTextQuery('');

  var words = folded.split(' ').where((word) => word.isNotEmpty).toList();
  if (words.isEmpty) return const MushafTextQuery('');

  // «البقرة:٢٥٥» / «2:255» — one reference, written once.
  final colon = folded.indexOf(':');
  if (colon >= 0) {
    final surah = _surahNumber(folded.substring(0, colon).trim(), names);
    final ayah = int.tryParse(folded.substring(colon + 1).trim());
    if (surah != null && ayah != null && _hasAyah(surah, ayah)) {
      return MushafAyahQuery(surah, ayah);
    }
  }

  // A keyword and a number: a juz, or a page.
  if (words.length == 2) {
    final number = int.tryParse(words.last);
    if (number != null) {
      if (_juzWords.contains(words.first) &&
          number >= 1 &&
          number <= kMushafAjza.length) {
        return MushafJuzQuery(number);
      }
      if (_pageWords.contains(words.first) &&
          number >= 1 &&
          number <= kMushafPageCount) {
        return MushafPageQuery(number);
      }
    }
  }

  // «البقرة آية ٢٥٥», «سورة البقرة»: the filler words mean nothing here, so
  // they are dropped and what is left is read again.
  words = <String>[
    for (final word in words)
      if (!_referenceFillers.contains(word)) word,
  ];
  if (words.isEmpty) return MushafTextQuery(folded);

  // A name (or a number) beside an āyah number — in either order, so both
  // «البقرة ٢٥٥» and «٢٥٥ البقرة» land on the same āyah.
  if (words.length == 2) {
    final leftNumber = int.tryParse(words[0]);
    final rightNumber = int.tryParse(words[1]);
    final left = _surahNumber(words[0], names);
    final right = _surahNumber(words[1], names);
    if (left != null && rightNumber != null && _hasAyah(left, rightNumber)) {
      return MushafAyahQuery(left, rightNumber);
    }
    if (right != null && leftNumber != null && _hasAyah(right, leftNumber)) {
      return MushafAyahQuery(right, leftNumber);
    }
  }

  if (words.length == 1) {
    // Above the surahs there is only one count left that a bare number names.
    final number = int.tryParse(words.single);
    if (number != null &&
        number > kMushafSurahs.length &&
        number <= kMushafPageCount) {
      return MushafPageQuery(number);
    }
  }

  // A surah named on its own — «البقرة», «آل عمران» (a name of two words),
  // «36» — is exactly what the surah list filters by, so the list is the
  // answer. Read on the *whole* query, so a multi-word name is not mistaken for
  // two words of text; the reference forms above have already been taken.
  final surah = _surahNumber(words.join(' '), names);
  if (surah != null) return MushafSurahQuery(surah);

  return MushafTextQuery(folded);
}

/// The surah [word] names: its folded name (or the beginning of it), or its
/// number. Null when it names none.
int? _surahNumber(String word, List<String> names) {
  if (word.isEmpty) return null;
  final limit = names.length < kMushafSurahs.length
      ? names.length
      : kMushafSurahs.length;
  // The **exact** name first: «الحج» must be al-Ḥajj (22) and never al-Ḥijr
  // (15), whose name begins with the same letters — and a name of one letter
  // («ص», «ق») is exact too, which is why only the prefix pass needs a floor.
  for (var surah = 1; surah <= limit; surah++) {
    if (normalizeArabicForSearch(names[surah - 1]) == word) return surah;
  }
  if (word.length >= 2) {
    // Then a prefix («البقر» → «البقرة»), which is how a member types when the
    // name is long.
    for (var surah = 1; surah <= limit; surah++) {
      if (normalizeArabicForSearch(names[surah - 1]).startsWith(word)) {
        return surah;
      }
    }
  }
  final number = int.tryParse(word);
  if (number != null && number >= 1 && number <= kMushafSurahs.length) {
    return number;
  }
  return null;
}

/// Whether [ayah] exists inside [surah] — the table's own count decides, so a
/// reference like «البقرة ٣٠٠» is text rather than a jump into nothing.
bool _hasAyah(int surah, int ayah) =>
    surah >= 1 &&
    surah <= kMushafSurahs.length &&
    ayah >= 1 &&
    ayah <= kMushafSurahs[surah - 1].ayahCount;
