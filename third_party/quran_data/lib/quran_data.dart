/// Offline Quran data and helpers for the mushaf reader (PRD Appendix A).
///
/// The mushaf is **100% local**: this package never touches the network and
/// the server never sends mushaf data. The text is the Uthmani `qcfData` glyph
/// stream, which must be drawn with the matching per-page QCF font — never with
/// a system font.
library;

import 'src/page_data.dart';
import 'src/quran_text.dart';
import 'src/suwar.dart';

export 'src/page_data.dart' show pageData;
export 'src/quran_text.dart' show quranText;
export 'src/suwar.dart' show surah;

/// The number of pages in the Madani mushaf.
const int totalPagesCount = 604;

/// The total number of ayahs in the Quran.
const int totalVerseCount = 6236;

/// The surah/ayah ranges drawn on [pageNumber] (1-based).
List<dynamic> getPageData(int pageNumber) {
  if (pageNumber < 1 || pageNumber > totalPagesCount) {
    throw ArgumentError.value(pageNumber, 'pageNumber', 'must be 1..604');
  }
  return pageData[pageNumber - 1] as List<dynamic>;
}

/// The Arabic surah name, e.g. `البقرة`.
String getSurahNameArabic(int surahNumber) {
  if (surahNumber < 1 || surahNumber > 114) {
    throw ArgumentError.value(surahNumber, 'surahNumber', 'must be 1..114');
  }
  return (surah[surahNumber - 1] as Map)['arabic'].toString();
}

/// The number of ayahs in [surahNumber].
int getVerseCount(int surahNumber) {
  if (surahNumber < 1 || surahNumber > 114) {
    throw ArgumentError.value(surahNumber, 'surahNumber', 'must be 1..114');
  }
  return int.parse((surah[surahNumber - 1] as Map)['aya'].toString());
}

/// Indexed once so a page render is O(verses), not O(6236).
final Map<String, Map<dynamic, dynamic>> _verseIndex = _buildVerseIndex();

Map<String, Map<dynamic, dynamic>> _buildVerseIndex() {
  final index = <String, Map<dynamic, dynamic>>{};
  for (final entry in quranText) {
    final verse = entry as Map<dynamic, dynamic>;
    index['${verse['surah_number']}:${verse['verse_number']}'] = verse;
  }
  return index;
}

Map<dynamic, dynamic> _verse(int surahNumber, int verseNumber) {
  final verse = _verseIndex['$surahNumber:$verseNumber'];
  if (verse == null) {
    throw ArgumentError('No verse $surahNumber:$verseNumber');
  }
  return verse;
}

/// The QCF glyph string for one ayah.
///
/// With [verseEndSymbol] (the default) the string keeps its final glyph — the
/// ayah-end marker — and any `\n` the page layout encodes. With it `false` both
/// the marker and a trailing newline are stripped.
String getVerseQCF(
  int surahNumber,
  int verseNumber, {
  bool verseEndSymbol = true,
}) {
  final qcfData = _verse(surahNumber, verseNumber)['qcfData'].toString();
  if (verseEndSymbol) return qcfData;
  final endsWithNewline = qcfData.endsWith('\n');
  return qcfData.substring(0, qcfData.length - (endsWithNewline ? 2 : 1));
}

/// The ayah-end glyph alone (the last glyph of the QCF string).
String getVerseNumberQCF(int surahNumber, int verseNumber) {
  final qcfData = _verse(surahNumber, verseNumber)['qcfData'].toString();
  final endsWithNewline = qcfData.endsWith('\n');
  return endsWithNewline
      ? qcfData.substring(qcfData.length - 2, qcfData.length - 1)
      : qcfData.substring(qcfData.length - 1);
}

/// The 1-based page that contains [surahNumber]:[verseNumber].
int getPageNumber(int surahNumber, int verseNumber) {
  for (var page = 0; page < pageData.length; page++) {
    final ranges = pageData[page] as List<dynamic>;
    for (final range in ranges) {
      final map = range as Map;
      if (map['surah'] == surahNumber &&
          map['start'] <= verseNumber &&
          map['end'] >= verseNumber) {
        return page + 1;
      }
    }
  }
  throw ArgumentError('No page for $surahNumber:$verseNumber');
}