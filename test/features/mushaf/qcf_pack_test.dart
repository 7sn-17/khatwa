import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';

/// Guards the bundled QCF layout pack.
///
/// A wrong or corrupted pack must never ship, so this test reads every page off
/// disk and re-proves the printed layout: 604 pages, 15 lines each, the two
/// 8-line openings excepted, every ayah once and in order, every page ending
/// on a verse, the 226 header/basmala lines, the word total, and each hash.
void main() {
  final root = Directory.current;
  final pagesDir = Directory('${root.path}/assets/qcf/pages');
  final manifest = jsonDecode(
    File('${root.path}/assets/qcf/manifest.json').readAsStringSync(),
  ) as Map<String, Object?>;
  final files = manifest['files']! as Map<String, Object?>;

  test('the pack has 604 files and a manifest entry for each', () {
    final onDisk = pagesDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .length;
    expect(onDisk, kQcfPageCount);
    expect(files.length, kQcfPageCount);
  });

  test('every page matches its manifest hash and its line grid', () {
    final ayahs = <String>[];
    final seen = <String>{};
    var words = 0;
    var headers = 0;
    var basmalas = 0;

    for (var page = 1; page <= kQcfPageCount; page++) {
      final name = 'page-${page.toString().padLeft(3, '0')}.json';
      final file = File('${pagesDir.path}/$name');
      expect(file.existsSync(), isTrue, reason: name);
      final text = file.readAsStringSync();

      final entry = files['$page']! as Map<String, Object?>;
      expect(
        sha256.convert(utf8.encode(text)).toString(),
        entry['sha256'],
        reason: 'hash of $name',
      );
      expect(utf8.encode(text).length, entry['bytes'], reason: 'size of $name');

      final doc = jsonDecode(text) as Map<String, Object?>;
      final parsed = QcfPage.fromJson(doc);
      expect(parsed.page, page);
      expect(parsed.lines.length, qcfLinesOnPage(page), reason: name);
      expect(
        parsed.lines.map((l) => l.number).toList(),
        List<int>.generate(qcfLinesOnPage(page), (i) => i + 1),
        reason: 'line numbers of $name',
      );

      for (final line in parsed.lines) {
        switch (line.type) {
          case QcfLineType.text:
            expect(line.words, isNotEmpty, reason: '$name:${line.number}');
            for (final word in line.words) {
              expect(word.glyphs, isNotEmpty);
              expect(word.location, matches(RegExp(r'^\d+:\d+$')));
              words++;
              if (!word.isVerseEnd && seen.add(word.location)) {
                ayahs.add(word.location);
              }
            }
          case QcfLineType.header:
            headers++;
            expect(line.surah, isNotNull);
            expect(line.words, isEmpty);
          case QcfLineType.basmala:
            basmalas++;
            expect(line.surah, isNotNull);
            expect(line.words, isEmpty);
        }
      }

      // A page may legitimately end on a surah header (page 76:15 is An-Nisa's
      // band), so the check is that the last **word** line ends on a verse.
      final lastText = parsed.lines.lastWhere((l) => l.isText);
      expect(
        lastText.words.last.isVerseEnd,
        isTrue,
        reason: '$name must end on a verse',
      );
    }

    expect(words, 83665, reason: 'words + verse-end markers');
    expect(headers, 114);
    expect(basmalas, 112);
    expect(ayahs.length, 6236, reason: 'every ayah appears once');
  });

  test('the ayahs are exactly 1:1 .. 114:6 in order', () {
    // Built from the same read as the previous test would be slow to repeat, so
    // the order is checked from the pack's page files directly.
    final ordered = <String>[];
    for (var page = 1; page <= kQcfPageCount; page++) {
      final name = 'page-${page.toString().padLeft(3, '0')}.json';
      final doc = jsonDecode(
        File('${pagesDir.path}/$name').readAsStringSync(),
      ) as Map<String, Object?>;
      final parsed = QcfPage.fromJson(doc);
      for (final line in parsed.lines) {
        for (final word in line.words) {
          if (!word.isVerseEnd && !ordered.contains(word.location)) {
            ordered.add(word.location);
          }
        }
      }
    }
    expect(ordered.first, '1:1');
    expect(ordered.last, '114:6');
    for (var i = 1; i < ordered.length; i++) {
      final prev = ordered[i - 1].split(':').map(int.parse).toList();
      final cur = ordered[i].split(':').map(int.parse).toList();
      final next = cur[0] == prev[0]
          ? cur[1] == prev[1] + 1
          : cur[0] == prev[0] + 1 && cur[1] == 1;
      expect(next, isTrue, reason: '${ordered[i - 1]} -> ${ordered[i]}');
    }
  });
}
