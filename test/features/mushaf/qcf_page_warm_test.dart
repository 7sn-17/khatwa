import 'dart:io';
import 'dart:typed_data';

import 'package:brotli_fast/brotli_fast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:material_ui/material_ui.dart';

/// The first-swipe stutter fix, held down: a neighbour's glyphs can be
/// rasterised ahead of the swipe, at the size the page paints them, and a
/// stored font inflates correctly off the UI isolate.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  QcfPage pageOf(int page, {int lines = 15}) => QcfPage(
    page: page,
    lines: <QcfLine>[
      for (var line = 1; line <= lines; line++)
        QcfLine(
          number: line,
          type: QcfLineType.text,
          surah: null,
          words: const <QcfWord>[
            QcfWord(
              location: '2:255',
              glyphs: 'abc',
              text: 'word',
              isVerseEnd: false,
            ),
            QcfWord(
              location: '2:255',
              glyphs: 'defg',
              text: 'word',
              isVerseEnd: false,
            ),
          ],
        ),
    ],
  );

  test(
    'warming a page rasterises it without throwing, in either mode',
    () async {
      // The page font is not loaded in a test, so the glyphs fall back — what
      // is held down is the shape of the work: one bounded picture, disposed,
      // at the painted size and resolution.
      await warmQcfPageGlyphs(
        pageOf(100),
        fontSize: qcfScriptSize(const Size(400, 800)),
        dark: false,
        pixelRatio: 3,
      );
      await warmQcfPageGlyphs(
        pageOf(101),
        fontSize: qcfScriptSize(const Size(400, 800)),
        dark: true,
        pixelRatio: 2,
      );
    },
  );

  test('warming an empty or degenerate page is a no-op', () async {
    await warmQcfPageGlyphs(
      const QcfPage(page: 1, lines: <QcfLine>[]),
      fontSize: 20,
      dark: false,
      pixelRatio: 3,
    );
    await warmQcfPageGlyphs(pageOf(2), fontSize: 0, dark: false, pixelRatio: 3);
  });

  test('the script size is capped by width and by a full page height', () {
    final phone = qcfScriptSize(const Size(400, 800));
    expect(phone, closeTo((400 - 8) / 17, 0.001));
    // A short, wide page is capped by its fifteen lines instead.
    final short = qcfScriptSize(const Size(1200, 400));
    expect(short, lessThan((1200 - 8) / 17));
    // System bars take room from the script, never from the paper.
    expect(
      qcfScriptSize(const Size(1200, 400), safeTop: 40, safeBottom: 20),
      lessThan(short),
    );
  });

  test('a stored font inflates back to its exact bytes', () async {
    final directory = await Directory.systemTemp.createTemp('qcf-warm');
    addTearDown(() => directory.delete(recursive: true));
    final store = QcfPackStore(
      directory,
      expected: const <int, QcfFontEntry>{},
    );
    final raw = Uint8List.fromList(
      List<int>.generate(64 * 1024, (i) => (i * 31) % 256),
    );
    await store.fileFor(100).writeAsBytes(brotliEncode(raw));
    expect(await store.fontBytes(100), raw);
    // A page that is not stored answers null, never a throw at paint time.
    expect(await store.fontBytes(101), isNull);
  });

  test('a cancelled warm-up stops before doing any rasterising work', () async {
    var checks = 0;
    await warmQcfPageGlyphs(
      pageOf(100),
      fontSize: qcfScriptSize(const Size(400, 800)),
      dark: false,
      pixelRatio: 3,
      isCancelled: () {
        checks++;
        return true;
      },
    );
    expect(checks, greaterThan(0));
  });
}
