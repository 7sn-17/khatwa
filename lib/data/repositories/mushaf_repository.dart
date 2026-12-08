import 'package:quran_data/quran_data.dart' as quran;

/// A surah's ayah range on one mushaf page.
class MushafRange {
  /// Creates a range.
  const MushafRange({
    required this.surah,
    required this.start,
    required this.end,
  });

  /// Reads one entry of the vendored `pageData` table.
  factory MushafRange.fromJson(Map<dynamic, dynamic> json) => MushafRange(
    surah: int.parse((json['surah'] as Object).toString()),
    start: int.parse((json['start'] as Object).toString()),
    end: int.parse((json['end'] as Object).toString()),
  );

  /// The surah number (1..114).
  final int surah;

  /// The first ayah on this page.
  final int start;

  /// The last ayah on this page.
  final int end;
}

/// The local mushaf: page ranges, surah names and the Uthmani glyph stream.
///
/// The mushaf is **100% local** (PRD Appendix A): nothing here touches
/// Supabase or the network, and the server never sends mushaf data. The QCF
/// text is only meaningful with the matching per-page font, so the UI must
/// never render it with a system font.
class MushafRepository {
  /// Creates the repository.
  const MushafRepository();

  /// The number of pages in the Madani mushaf.
  static const int pageCount = quran.totalPagesCount;

  /// [page] clamped to a real page number.
  int clampPage(int page) => page.clamp(1, pageCount);

  /// The surah/ayah ranges drawn on [page].
  List<MushafRange> pageRanges(int page) => [
    for (final range in quran.getPageData(clampPage(page)))
      MushafRange.fromJson(range as Map<dynamic, dynamic>),
  ];

  /// The Arabic name of [surah].
  String surahName(int surah) => quran.getSurahNameArabic(surah);

  /// The number of ayahs in [surah].
  int verseCount(int surah) => quran.getVerseCount(surah);

  /// The QCF glyph string for [surah]:[verse], including its ayah-end marker.
  String verseQcf(int surah, int verse) => quran.getVerseQCF(surah, verse);

  /// The 1-based page that contains [surah]:[verse].
  int pageOf(int surah, int verse) => quran.getPageNumber(surah, verse);
}
