import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/data/repositories/mushaf_repository.dart';

void main() {
  const repository = MushafRepository();

  test('page 1 is Al-Fatiha and page 2 starts Al-Baqarah', () {
    final first = repository.pageRanges(1);
    expect(first, hasLength(1));
    expect(first.single.surah, 1);
    expect(first.single.start, 1);
    expect(first.single.end, 7);

    final second = repository.pageRanges(2);
    expect(second.single.surah, 2);
    expect(second.single.start, 1);
    expect(second.single.end, 5);
  });

  test('the last page holds the three short surahs', () {
    final last = repository.pageRanges(604);
    expect(last.map((range) => range.surah).toList(), [112, 113, 114]);
  });

  test('pages are clamped to 1..604', () {
    expect(repository.clampPage(0), 1);
    expect(repository.clampPage(605), 604);
    expect(MushafRepository.pageCount, 604);
  });

  test('surah names and ayah counts come from the local data', () {
    expect(repository.surahName(1), 'الفاتحة');
    expect(repository.surahName(2), 'البقرة');
    expect(repository.verseCount(1), 7);
    expect(repository.verseCount(2), 286);
  });

  test('an ayah maps to its page', () {
    expect(repository.pageOf(1, 1), 1);
    // Ayat al-Kursi.
    expect(repository.pageOf(2, 255), 42);
  });

  test('QCF text is the private-use glyph stream, not normal Arabic', () {
    final glyphs = repository.verseQcf(1, 1);
    expect(glyphs, isNotEmpty);
    // U+FC01..U+FDFF are the QCF private-use code points.
    expect(glyphs.codeUnitAt(0), inInclusiveRange(0xFC01, 0xFDFF));
  });
}
