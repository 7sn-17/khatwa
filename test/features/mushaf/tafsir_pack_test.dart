import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/data/tafsir_store.dart';

/// Guards the bundled tafsir corpus.
///
/// The books are published text: they are shipped **unmodified**, with the
/// publisher and the edition named. So this test proves what is committed is
/// complete and honest — every ayah the printed pack carries has exactly one
/// explanation in each book, nothing else is there, no entry is empty, and the
/// registry states who published each book and which edition it is.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final root = Directory.current;
  final manifest = TafsirManifest.fromJson(
    jsonDecode(
      File('${root.path}/assets/tafsir/manifest.json').readAsStringSync(),
    ) as Map<String, Object?>,
  );

  /// Every `surah:ayah` the printed pages carry, from the bundled layout pack.
  Map<int, Set<int>> printedAyahs() {
    final pages = Directory('${root.path}/assets/qcf/pages');
    final bySurah = <int, Set<int>>{};
    for (var page = 1; page <= kQcfPageCount; page++) {
      final file = File(
        '${pages.path}/page-${page.toString().padLeft(3, '0')}.json',
      );
      final parsed = QcfPage.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
      );
      for (final line in parsed.lines) {
        for (final word in line.words) {
          if (word.isVerseEnd) continue;
          bySurah.putIfAbsent(word.surah, () => <int>{}).add(word.ayah);
        }
      }
    }
    return bySurah;
  }

  test('both books are registered, with a publisher and an edition', () {
    expect(manifest.sources, hasLength(2));
    expect(manifest.attribution, 'QuranEnc.com');
    expect(manifest.defaultSource?.id, 'moyassar');
    for (final source in manifest.sources) {
      expect(source.name, isNotEmpty, reason: source.id);
      expect(source.nameEn, isNotEmpty, reason: source.id);
      expect(source.publisher, isNotEmpty, reason: source.id);
      expect(source.publisherEn, isNotEmpty, reason: source.id);
      expect(source.edition, isNotEmpty, reason: source.id);
      expect(source.editionEn, isNotEmpty, reason: source.id);
      expect(source.ayahCount, 6236, reason: source.id);
      // The publisher's own name and the source, exactly as its terms ask.
      expect(source.publisher, isNot('QuranEnc.com'));
    }
    expect(
      manifest.byId('mukhtasar')?.publisher,
      'مركز تفسير للدراسات القرآنية',
    );
    expect(
      manifest.byId('moyassar')?.publisher,
      'مجمع الملك فهد لطباعة المصحف الشريف',
    );
    expect(manifest.byId('moyassar')?.edition, 'إصدار ١.٠.٠');
  });

  for (final source in manifest.sources) {
    test(
      '${source.id} explains every printed ayah, once, and nothing else',
      () {
        final expected = printedAyahs();
        final folder = Directory('${root.path}/assets/tafsir/${source.id}');
        expect(folder.existsSync(), isTrue, reason: source.id);

        final files = folder
            .listSync()
            .whereType<File>()
            .where((file) => file.path.endsWith('.json'))
            .toList();
        expect(files, hasLength(114), reason: source.id);

        final seen = <String>{};
        for (var surah = 1; surah <= 114; surah++) {
          final file = File(
            '${folder.path}/${surah.toString().padLeft(3, '0')}.json',
          );
          expect(file.existsSync(), isTrue, reason: '$surah of ${source.id}');
          final doc =
              jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
          final ayahs = doc['ayah']! as Map<String, Object?>;
          final wanted = expected[surah] ?? const <int>{};
          expect(
            ayahs.keys.map(int.parse).toSet(),
            wanted,
            reason: 'ayahs of $surah in ${source.id}',
          );
          for (final entry in ayahs.entries) {
            final text = entry.value! as String;
            expect(text.trim(), isNotEmpty, reason: '$surah:${entry.key}');
            expect(
              text.contains('<') || text.contains('>'),
              isFalse,
              reason: 'markup in $surah:${entry.key}',
            );
            expect(
              seen.add('$surah:${entry.key}'),
              isTrue,
              reason: 'duplicate $surah:${entry.key}',
            );
          }
        }
        expect(seen, hasLength(6236), reason: source.id);
      },
    );
  }

  test('the books are declared as assets and the store reads them', () async {
    // The tests above read the files off disk; this one goes through the real
    // bundle, which is where a missing `assets:` declaration would show up —
    // on a member's phone, and nowhere else.
    expect(await rootBundle.load('assets/tafsir/manifest.json'), isNotNull);
    final store = TafsirStore();
    final manifest = await store.manifest();
    expect(manifest.sources, hasLength(2));
    expect(await store.ayah('moyassar', 1, 1), isNotNull);
    expect(await store.ayah('mukhtasar', 114, 6), isNotNull);
  });
}
