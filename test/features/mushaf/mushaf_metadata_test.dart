import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';

void main() {
  test('the surah table is complete and ordered', () {
    expect(kMushafSurahs, hasLength(114));
    expect(kMushafSurahs.first.number, 1);
    expect(kMushafSurahs.first.startPage, 1);
    expect(kMushafSurahs.last.number, 114);
    var previous = 0;
    for (final surah in kMushafSurahs) {
      expect(surah.startPage, inInclusiveRange(1, kMushafPageCount));
      // Short surahs may share a page, so the pages never go backwards.
      expect(surah.startPage, greaterThanOrEqualTo(previous));
      expect(surah.ayahCount, greaterThan(0));
      previous = surah.startPage;
    }
    // The last three surahs live on the last page together.
    expect(
      kMushafSurahs.sublist(111).map((s) => s.startPage),
      everyElement(604),
    );
  });

  group("the tab's search rule", () {
    const List<String> names = <String>[
      'الفاتحة',
      'البقرة',
      'آل عمران',
      'النساء',
    ];

    test('finds a surah by name, folded', () {
      expect(mushafSurahMatches(2, 'البقرة', names), isTrue);
      // Diacritics and hamza forms are the member typing fast, not a different
      // surah.
      expect(mushafSurahMatches(3, 'ال عمران', names), isTrue);
      expect(mushafSurahMatches(3, 'آل عمران', names), isTrue);
      expect(mushafSurahMatches(2, 'الناس', names), isFalse);
    });

    test('finds a surah by its own number, or by a page inside it', () {
      expect(mushafSurahMatches(6, '6', names), isTrue);
      final start = kMushafSurahs[5].startPage;
      final after = kMushafSurahs[6].startPage;
      expect(mushafSurahMatches(6, '$start', names), isTrue);
      // The next surah's first page belongs to the next surah.
      expect(mushafSurahMatches(6, '$after', names), isFalse);
      expect(mushafSurahMatches(7, '$after', names), isTrue);
      // A page of the last surah is not a page of the first.
      expect(mushafSurahMatches(1, '604', names), isFalse);
      expect(mushafSurahMatches(114, '604', names), isTrue);
    });

    test('an empty query keeps every surah', () {
      expect(mushafSurahMatches(1, '', names), isTrue);
      expect(mushafSurahMatches(2, '   ', names), isTrue);
    });
  });

  test('the juz table is complete and ordered', () {
    expect(kMushafAjza, hasLength(30));
    expect(kMushafAjza.first.startPage, 1);
    expect(kMushafAjza.last.number, 30);
    expect(kMushafAjza.last.startPage, 582);
    var previous = 0;
    for (final juz in kMushafAjza) {
      expect(juz.startPage, inInclusiveRange(1, kMushafPageCount));
      expect(juz.startPage, greaterThan(previous));
      previous = juz.startPage;
    }
  });

  test('a page maps to its surah and its juz', () {
    expect(mushafSurahOfPage(1), 1);
    expect(mushafSurahOfPage(2), 2);
    expect(mushafSurahOfPage(49), 2);
    expect(mushafSurahOfPage(50), 3);
    expect(mushafSurahOfPage(604), 114);
    expect(mushafJuzOfPage(1), 1);
    expect(mushafJuzOfPage(21), 1);
    expect(mushafJuzOfPage(22), 2);
    expect(mushafJuzOfPage(604), 30);
  });

  test('a surah number maps to its metadata', () {
    expect(mushafSurahOf(1).startPage, 1);
    expect(mushafSurahOf(1).ayahCount, 7);
    expect(mushafSurahOf(2).startPage, 2);
    expect(mushafSurahOf(2).ayahCount, 286);
    // Out-of-range numbers are clamped rather than throwing at a tap.
    expect(mushafSurahOf(0).number, 1);
    expect(mushafSurahOf(999).number, 114);
  });

  test('pages clamp to the printed mushaf', () {
    expect(clampMushafPage(0), 1);
    expect(clampMushafPage(605), kMushafPageCount);
    expect(kMushafPageCount, 604);
  });

  test('a page names every surah printed on it', () {
    // Inside one surah: one name.
    expect(mushafSurahsOnPage(1), <int>[1]);
    expect(mushafSurahsOnPage(2), <int>[2]);
    expect(mushafSurahsOnPage(293), <int>[18]);
    // The last page carries the three short surahs that share it.
    expect(mushafSurahsOnPage(604), <int>[112, 113, 114]);
    // A whole page never ends up nameless, and no surah is invented.
    final named = <int>{};
    for (var page = 1; page <= kMushafPageCount; page++) {
      final surahs = mushafSurahsOnPage(page);
      expect(surahs, isNotEmpty, reason: 'page $page has no surah');
      named.addAll(surahs);
    }
    expect(named, hasLength(kMushafSurahs.length));
    expect(mushafSurahsOnPage(0), <int>[1]);
    expect(mushafSurahsOnPage(999), <int>[112, 113, 114]);
  });
}

// The Mushaf tab's search rule, tested where it lives rather than through a
// screen: the tab passes its own localised names in.
void _searchTests() {}
