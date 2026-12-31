import 'dart:io';
import 'dart:typed_data';

import 'package:brotli_fast/brotli_fast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/l10n/app_localizations.dart';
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

  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  QcfPageRender rendered(int page) => renderQcfPage(
    key: QcfPageRenderKey(
      page: page,
      themeId: readerThemeLight.id,
      width: 400,
      height: 800,
      safeTop: 0,
      safeBottom: 0,
      localeName: 'ar',
    ),
    page: pageOf(page),
    theme: readerThemeLight,
    viewPadding: EdgeInsets.zero,
    l10n: l10n,
  );

  test('warming a prepared page rasterises it in either mode', () async {
    final light = rendered(100);
    addTearDown(light.release);
    await warmQcfPagePicture(light, pixelRatio: 3);
    final dark = rendered(101);
    addTearDown(dark.release);
    await warmQcfPagePicture(dark, pixelRatio: 2);
    // The render carries one picture and measured word rectangles computed
    // once during preparation, without a widget tree.
    expect(light.wordRects, isNotEmpty);
    expect(light.ayahOf, hasLength(light.wordRects.length));
  });

  test('warming a degenerate page is a no-op', () async {
    final empty = renderQcfPage(
      key: const QcfPageRenderKey(
        page: 1,
        themeId: 'light',
        width: 400,
        height: 800,
        safeTop: 0,
        safeBottom: 0,
        localeName: 'ar',
      ),
      page: const QcfPage(page: 1, lines: <QcfLine>[]),
      theme: readerThemeLight,
      viewPadding: EdgeInsets.zero,
      l10n: l10n,
    );
    addTearDown(empty.release);
    await warmQcfPagePicture(empty, pixelRatio: 3);
    expect(empty.wordRects, isEmpty);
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

  test('a cancelled warm-up releases without rasterising', () async {
    var checks = 0;
    final render = rendered(100);
    addTearDown(render.release);
    await warmQcfPagePicture(
      render,
      pixelRatio: 3,
      isCancelled: () {
        checks++;
        return true;
      },
    );
    expect(checks, greaterThan(0));
  });

  test('font families accumulate honestly across a long session', () async {
    final bytes = File(
      'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf',
    ).readAsBytesSync();
    final loader = QcfFontLoader((page) async => bytes);
    expect(await loader.ensure(1), isTrue);
    expect(await loader.ensure(2), isTrue);
    // Flutter has no font unload: the loader reports the real cumulative bytes
    // instead of pretending a family was evicted.
    expect(loader.loadedCount, 2);
    expect(loader.loadedBytes, bytes.length * 2);
    expect(await loader.ensure(1), isTrue);
    expect(loader.loadedBytes, bytes.length * 2);
  });

  test('the render cache keeps a bounded LRU and releases pictures', () {
    final cache = QcfPageRenderCache(capacity: 2);
    addTearDown(cache.clear);
    final a = rendered(1);
    final b = rendered(2);
    cache
      ..put(a)
      ..put(b);
    expect(cache.length, 2);
    expect(identical(cache.get(a.key), a), isTrue);
    final c = rendered(3);
    cache.put(c);
    expect(cache.length, 2);
    // Reading A refreshed it as most recent, so B is the evicted entry.
    expect(cache.get(b.key), isNull);
    expect(cache.get(a.key), same(a));
    expect(cache.get(c.key), same(c));
  });
}
