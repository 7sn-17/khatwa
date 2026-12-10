import 'package:khatwa/data/repositories/mushaf_repository.dart';
import 'package:khatwa/logic/providers/mushaf_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_page_provider.g.dart';

/// One verse drawn on a mushaf page.
///
/// Carries its surah/ayah numbers and the QCF glyph string, which
/// already includes the ayah-end marker.
class MushafPageVerse {
  /// Creates a [MushafPageVerse].
  const MushafPageVerse({
    required this.surah,
    required this.verse,
    required this.qcf,
  });

  /// The surah number (1..114).
  final int surah;

  /// The ayah number inside [surah].
  final int verse;

  /// The QCF glyphs for this verse, ayah-end marker included.
  final String qcf;
}

/// An immutable, cheap-to-rebuild model of a whole mushaf page.
class MushafPage {
  /// Creates a [MushafPage].
  const MushafPage({
    required this.page,
    required this.verses,
    required this.showsBasmala,
  });

  /// The 1-based page number.
  final int page;

  /// The page's verses, in reading order.
  final List<MushafPageVerse> verses;

  /// Whether the page opens a surah that draws the Basmala ornament
  /// above its first ayah. False for Al-Fatiha, whose basmala is its
  /// own first ayah, and for At-Tawbah, which has none.
  final bool showsBasmala;
}

/// The verses of one mushaf page, built from the local repository.
///
/// 100% local and cheap: a synchronous read of the vendored page table
/// wrapped in a future so the reader can render it as an `AsyncValue`.
/// Kept alive per page, so paging back and forth never rebuilds it.
@Riverpod(keepAlive: true)
Future<MushafPage> mushafPage(Ref ref, int page) =>
    Future<MushafPage>.syncValue(
      _buildPage(ref.watch(mushafRepositoryProvider), page),
    );

/// Reads one page's ranges and flattens them into ordered verses.
MushafPage _buildPage(MushafRepository repository, int page) {
  final clamped = repository.clampPage(page);
  final ranges = repository.pageRanges(clamped);
  final verses = <MushafPageVerse>[
    for (final range in ranges)
      for (var verse = range.start; verse <= range.end; verse++)
        MushafPageVerse(
          surah: range.surah,
          verse: verse,
          qcf: repository.verseQcf(range.surah, verse),
        ),
  ];
  final first = ranges.isEmpty ? null : ranges.first;
  final showsBasmala =
      first != null && first.start == 1 && first.surah != 1 && first.surah != 9;
  return MushafPage(page: clamped, verses: verses, showsBasmala: showsBasmala);
}
