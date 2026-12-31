import 'dart:convert';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_font_loader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/presentation/ayah_selection.dart';
import 'package:khatwa/features/mushaf/presentation/qcf_page_view.dart';
import 'package:khatwa/features/mushaf/presentation/surah_header_band.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Guards the page's own gestures and its frame, against the **real** printed
/// pack.
///
/// The bug this file exists for: the page measured its words against a `Stack`
/// that was never given the key it was measured by, so every selection was
/// built from an empty list of rectangles — a tap could select nothing, no
/// handles ever appeared, and the bar never came up.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  QcfPage pageOf(int page) => QcfPage.fromJson(
    jsonDecode(
      File('assets/qcf/pages/page-${page.toString().padLeft(3, '0')}.json')
          .readAsStringSync(),
    ) as Map<String, Object?>,
  );

  /// The page's words are drawn in a page font. In a test the real QCF glyphs
  /// are not on the phone, so the app's own Arabic face stands in — the glyph
  /// codes still lay out, and every word still has a rectangle, which is what
  /// the selection reads.
  setUpAll(() async {
    final bytes = File(
      'assets/fonts/ibm_plex_sans_arabic/IBMPlexSansArabic-Regular.ttf',
    ).readAsBytesSync();
    for (final page in <int>[1, 2, 3]) {
      final loader = FontLoader(QcfFontLoader.familyOf(page))
        ..addFont(Future<ByteData>.syncValue(ByteData.sublistView(bytes)));
      await loader.load();
    }
  });

  Widget harness(
    QcfPage page, {
    VoidCallback? onSingleTap,
    VoidCallback? onSelect,
    VoidCallback? onToggleZoom,
    ThemeData? theme,
  }) {
    final transform = TransformationController();
    addTearDown(transform.dispose);
    return MaterialApp(
      theme: theme,
      locale: const Locale('ar'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: QcfPageBody(
          page: page,
          transform: transform,
          onSingleTap: onSingleTap ?? () {},
          onToggleZoom: onToggleZoom ?? () {},
          onSelect: onSelect ?? () {},
          onListen: (_) {},
          bookmarkedAyahs: const <String>{},
          onToggleBookmark: (_) {},
        ),
      ),
    );
  }

  QcfPageBodyState bodyState(WidgetTester tester) =>
      tester.state<QcfPageBodyState>(find.byType(QcfPageBody));

  /// The global centre of a word, computed from the prepared page drawing.
  Offset wordCenter(
    WidgetTester tester,
    QcfPage page,
    int line, [
    int word = 0,
  ]) {
    var index = 0;
    for (var i = 0; i < line; i++) {
      if (page.lines[i].isText) index += page.lines[i].words.length;
    }
    index += word;
    return tester.getTopLeft(find.byType(QcfPageBody)) +
        bodyState(tester).debugWordRects[index].center;
  }

  Rect wordRect(WidgetTester tester, QcfPage page, int line) {
    var index = 0;
    for (var i = 0; i < line; i++) {
      if (page.lines[i].isText) index += page.lines[i].words.length;
    }
    return bodyState(tester).debugWordRects[index]
        .shift(tester.getTopLeft(find.byType(QcfPageBody)));
  }

  /// Two taps at [center] inside the double-tap window.
  Future<void> doubleTapWord(WidgetTester tester, Offset center) async {
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(center);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  }

  testWidgets('the page is one prepared drawing, not word widgets', (
    tester,
  ) async {
    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();

    final body = find.byType(QcfPageBody);
    expect(
      find.descendant(of: body, matching: find.byType(Text)),
      findsNothing,
      reason: 'no per-word or strip Text widgets remain on the page',
    );
    expect(
      find.descendant(of: body, matching: find.byType(FittedBox)),
      findsNothing,
    );
    var words = 0;
    for (final line in page.lines) {
      if (line.isText) words += line.words.length;
    }
    expect(bodyState(tester).debugWordRects, hasLength(words));
  });

  testWidgets('two taps on an ayah select it and raise its bar', (
    tester,
  ) async {
    final page = pageOf(3);
    var selected = 0;
    await tester.pumpWidget(harness(page, onSelect: () => selected++));
    await tester.pumpAndSettle();

    // Nothing is selected yet, and nothing is measured for show.
    expect(find.byType(AyahSelectionBar), findsNothing);

    await doubleTapWord(tester, wordCenter(tester, page, 0));

    expect(
      find.byType(AyahSelectionBar),
      findsOneWidget,
      reason: 'two taps on an ayah must select it',
    );
    expect(selected, 1);
    // The bar names the ayah the tap landed on.
    expect(find.textContaining('البقرة'), findsWidgets);
  });

  testWidgets('one tap on an ayah does not select it', (tester) async {
    final page = pageOf(3);
    var chrome = 0;
    var selected = 0;
    await tester.pumpWidget(
      harness(page, onSingleTap: () => chrome++, onSelect: () => selected++),
    );
    await tester.pumpAndSettle();

    // One tap answers after the double-tap window, so nothing happens at once.
    await tester.tapAt(wordCenter(tester, page, 0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(find.byType(AyahSelectionBar), findsNothing);
    expect(chrome, 0);

    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(
      find.byType(AyahSelectionBar),
      findsNothing,
      reason: 'a single tap must not mark an ayah',
    );
    expect(selected, 0);
    expect(chrome, 1, reason: 'it is the chrome, once the window has closed');
  });

  testWidgets('the handles and the wash are drawn once an ayah is marked', (
    tester,
  ) async {
    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();
    await doubleTapWord(tester, wordCenter(tester, page, 0));

    // Two handles, one at each end of the selection.
    expect(find.byType(AyahSelectionHandle), findsNWidgets(2));
    // The bar carries the five actions, «تفسير» first.
    expect(find.text('تفسير'), findsOneWidget);
    expect(find.text('نسخ'), findsOneWidget);
    expect(find.text('مشاركة'), findsOneWidget);
    expect(find.text('علامة'), findsOneWidget);
  });

  testWidgets('a handle drag anchors the far end and snaps ayah by ayah', (
    tester,
  ) async {
    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();
    await doubleTapWord(tester, wordCenter(tester, page, 0));

    final startBefore = tester.getCenter(
      find.byType(AyahSelectionHandle).first,
    );
    final endBefore = tester.getCenter(find.byType(AyahSelectionHandle).last);

    // Pull the far handle down the page. The finger is aimed at the middle of
    // the page — well past the ayah the mark started on, and the page carries
    // many ayahs — so the end has to snap on to another one.
    final body = tester.getRect(find.byType(QcfPageBody));
    final gesture = await tester.startGesture(endBefore);
    await tester.pump(const Duration(milliseconds: 20));
    // A finger moves in steps, not one jump.
    await gesture.moveTo(Offset.lerp(endBefore, body.center, 0.5)!);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(body.center);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.up();
    await tester.pumpAndSettle();

    String bar() => tester
        .widgetList<Text>(find.byType(Text))
        .map((text) => text.data ?? '')
        .where((line) => line.isNotEmpty)
        .join(' | ');

    // The dragged end followed the finger, and the selection is now a range of
    // whole ayahs (the bar reads «البقرة ٦–١٦» rather than one ayah).
    expect(
      find.textContaining('–'),
      findsOneWidget,
      reason: 'the bar says: ${bar()}',
    );
    // The end that was not dragged has not moved: it is the gesture's anchor.
    expect(
      tester.getCenter(find.byType(AyahSelectionHandle).first),
      startBefore,
      reason: 'the bar says: ${bar()}',
    );
    expect(
      tester.getCenter(find.byType(AyahSelectionHandle).last),
      isNot(endBefore),
      reason: 'the bar says: ${bar()}',
    );
  });

  testWidgets('reaching the middle of an ayah selects it on release', (
    tester,
  ) async {
    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();
    await doubleTapWord(tester, wordCenter(tester, page, 0));

    final endBefore = tester.getCenter(find.byType(AyahSelectionHandle).last);
    // Ayah 2:8 fills line 3; aim at the middle of its own span, not at an
    // exact boundary word or verse marker.
    final targetLine = page.lines.where((line) => line.isText).elementAt(3);
    final targetLineIndex = page.lines.indexOf(targetLine);
    final target = wordCenter(
      tester,
      page,
      targetLineIndex,
      targetLine.words.length ~/ 2,
    );

    final gesture = await tester.startGesture(endBefore);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(Offset.lerp(endBefore, target, 0.5)!);
    await tester.pump(const Duration(milliseconds: 20));
    await gesture.moveTo(target);
    await tester.pump(const Duration(milliseconds: 20));
    final live = tester.widget<AyahSelectionBar>(find.byType(AyahSelectionBar));
    expect(live.reference, contains('6–8'));
    await gesture.up();
    await tester.pumpAndSettle();

    final bar = tester.widget<AyahSelectionBar>(find.byType(AyahSelectionBar));
    expect(bar.reference, contains('6–8'));
  });

  testWidgets('tapping the ayah already selected keeps it', (tester) async {
    final page = pageOf(3);
    var selected = 0;
    await tester.pumpWidget(harness(page, onSelect: () => selected++));
    await tester.pumpAndSettle();

    await doubleTapWord(tester, wordCenter(tester, page, 0));
    await doubleTapWord(tester, wordCenter(tester, page, 0));

    expect(find.byType(AyahSelectionBar), findsOneWidget);
    expect(selected, 1, reason: 'the second mark is not a new selection');
  });

  testWidgets('two taps on the page paper are the reader zoom', (tester) async {
    final page = pageOf(3);
    var zoomed = 0;
    await tester.pumpWidget(harness(page, onToggleZoom: () => zoomed++));
    await tester.pumpAndSettle();

    // On the page's own paper, where no word can be meant, two taps zoom.
    await tester.tapAt(const Offset(3, 3));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(3, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(zoomed, 1);
    expect(find.byType(AyahSelectionBar), findsNothing);
  });

  testWidgets('a tap on the page margins is the chrome, never a selection', (
    tester,
  ) async {
    final page = pageOf(3);
    var chrome = 0;
    await tester.pumpWidget(harness(page, onSingleTap: () => chrome++));
    await tester.pumpAndSettle();

    await tester.tapAt(const Offset(3, 3));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    expect(chrome, 1);
    expect(find.byType(AyahSelectionBar), findsNothing);
  });

  testWidgets('the strips name the surah, the juz and the page', (
    tester,
  ) async {
    await tester.pumpWidget(harness(pageOf(3)));
    await tester.pumpAndSettle();

    // Page 3 is Al-Baqarah's second page, in the first juz.
    final render = bodyState(tester).debugRender!;
    expect(render.surahName, contains('البقرة'));
    expect(render.juzLabel, contains('الجزء'));
    expect(render.pageLabel, '٣');
    expect(render.fontFamily, QcfFontLoader.familyOf(3));
    // The strips are part of the single recorded drawing, not Text widgets.
    expect(find.textContaining('البقرة'), findsNothing);
    expect(find.text('٣'), findsNothing);
  });

  testWidgets('the page fills the screen between the two thin strips', (
    tester,
  ) async {
    // The frame's margins and hairline are gone (owner, 2026-12-16c): a page is
    // the screen, and the only thing outside the script is the strip carrying
    // the surah and the juz above it and the page's number below it.
    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();

    final body = tester.getRect(find.byType(QcfPageBody));

    final slot =
        wordRect(tester, page, 1).center.dy -
        wordRect(tester, page, 0).center.dy;
    final first = wordRect(tester, page, 0).center.dy;
    var lastIndex = page.lines.length - 1;
    while (lastIndex > 0 && !page.lines[lastIndex].isText) {
      lastIndex--;
    }
    final last = wordRect(tester, page, lastIndex).center.dy;

    // At most a slot and a half of page furniture at either end: the script
    // reaches both edges instead of sitting in the middle of the screen.
    expect(first - body.top, lessThan(slot * 1.5));
    expect(body.bottom - last, lessThan(slot * 1.5));
  });

  testWidgets('the basmala is in the prepared drawing on its own line', (
    tester,
  ) async {
    await tester.pumpWidget(harness(pageOf(2)));
    await tester.pumpAndSettle();

    final render = bodyState(tester).debugRender!;
    expect(render.basmalaAsset, 'assets/images/basmala.png');
    expect(render.basmalaRects, hasLength(1));
    expect(render.basmalaRects.first.isEmpty, isFalse);
  });

  testWidgets("the approved band is the artwork, in the mode's own version", (
    tester,
  ) async {
    await tester.pumpWidget(harness(pageOf(2)));
    await tester.pumpAndSettle();

    var render = bodyState(tester).debugRender!;
    expect(render.headerAsset, SurahHeaderBand.assetFor(dark: false));
    expect(render.surahName, contains('البقرة'));

    await tester.pumpWidget(harness(pageOf(2), theme: ThemeData.dark()));
    await tester.pumpAndSettle();
    render = bodyState(tester).debugRender!;
    expect(render.headerAsset, SurahHeaderBand.assetFor(dark: true));
  });

  testWidgets('a short page keeps the script size and centres its block', (
    tester,
  ) async {
    // Page 1 has eight lines. It used to stretch them over the whole height,
    // which left voids between them and looked wrong; it now keeps the same
    // line as every other page and sits as a centred block instead.
    await tester.pumpWidget(harness(pageOf(1)));
    await tester.pumpAndSettle();

    final firstPage = pageOf(1);
    final shortSpacing =
        wordRect(tester, firstPage, 2).center.dy -
        wordRect(tester, firstPage, 1).center.dy;

    final page3 = pageOf(3);
    await tester.pumpWidget(harness(page3));
    await tester.pumpAndSettle();
    final fullSpacing =
        wordRect(tester, page3, 1).center.dy -
        wordRect(tester, page3, 0).center.dy;

    expect(
      shortSpacing,
      closeTo(fullSpacing, 1),
      reason: 'the script size must not change from a short page to a full one',
    );

    // And the block is centred: as much air above it as below it, within the
    // strip the page keeps for its own furniture. The block is eight slots —
    // the band and seven text lines — so its top is a slot and a half above the
    // first text line's centre, and its bottom half a slot below the last
    // one's.
    await tester.pumpWidget(harness(firstPage));
    await tester.pumpAndSettle();
    final body = tester.getRect(find.byType(QcfPageBody));
    final slot = shortSpacing;
    final blockTop = wordRect(tester, firstPage, 1).center.dy - 1.5 * slot;
    final blockBottom = wordRect(tester, firstPage, 7).center.dy + 0.5 * slot;
    final topGap = blockTop - body.top;
    final bottomGap = body.bottom - blockBottom;
    expect(
      (topGap - bottomGap).abs(),
      lessThan(slot),
      reason: 'the short page must be balanced, not crammed to the top',
    );
    expect(
      topGap,
      greaterThan(slot * 2),
      reason: 'the short page must breathe, not start at the strip',
    );
  });

  testWidgets('a seeded ayah is selected and shown once the page is laid out', (
    tester,
  ) async {
    final page = pageOf(3);
    final location = page.lines
        .firstWhere((line) => line.isText)
        .words
        .first
        .location;
    final transform = TransformationController();
    addTearDown(transform.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: QcfPageBody(
            page: page,
            transform: transform,
            onSingleTap: () {},
            onToggleZoom: () {},
            onSelect: () {},
            onListen: (_) {},
            seed: QcfSeed(location),
            bookmarkedAyahs: const <String>{},
            onToggleBookmark: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(AyahSelectionBar), findsOneWidget);
  });

  testWidgets('the surah band keeps its shape and its space from the edges', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(392, 800)
      ..devicePixelRatio = 1
      ..padding = FakeViewPadding.zero
      ..viewPadding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(harness(pageOf(2)));
    await tester.pumpAndSettle();

    final page = tester.getRect(find.byType(QcfPageBody));
    final render = bodyState(tester).debugRender!;
    final band = render.headerBandRects.first.shift(page.topLeft);

    // The artwork's own shape — never stretched, never cropped.
    expect(
      band.width / band.height,
      closeTo(SurahHeaderBand.artworkAspect, 0.05),
    );
    // And it stops short of both edges.
    expect(band.width, lessThan(page.width));
    expect(band.left, greaterThan(page.left + 8));
    expect(band.right, lessThan(page.right - 8));
  });

  testWidgets('the two strips clear the system bars', (tester) async {
    tester.view
      ..physicalSize = const Size(392, 800)
      ..devicePixelRatio = 1
      // A status bar and a gesture bar, as a real phone reports them.
      ..padding = const FakeViewPadding(top: 24, bottom: 48)
      ..viewPadding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);

    final page = pageOf(3);
    await tester.pumpWidget(harness(page));
    await tester.pumpAndSettle();

    final body = tester.getRect(find.byType(QcfPageBody));
    final render = bodyState(tester).debugRender!;
    final surah = render.surahLabelRect.shift(body.topLeft);
    final number = render.pageNumberRect.shift(body.topLeft);

    // The print sits *inside* both bars instead of under them, while the paper
    // still reaches the screen's edges.
    expect(surah.top, greaterThanOrEqualTo(body.top + 23.5));
    expect(number.bottom, lessThanOrEqualTo(body.bottom - 47.5));
  });

  testWidgets('a new seed on the same page selects the ayah at once', (
    tester,
  ) async {
    final page = pageOf(3);
    final location = page.lines
        .firstWhere((line) => line.isText)
        .words
        .first
        .location;
    final transform = TransformationController();
    addTearDown(transform.dispose);
    Widget body(QcfSeed? seed) => MaterialApp(
      locale: const Locale('ar'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: QcfPageBody(
          page: page,
          transform: transform,
          onSingleTap: () {},
          onToggleZoom: () {},
          onSelect: () {},
          onListen: (_) {},
          seed: seed,
          bookmarkedAyahs: const <String>{},
          onToggleBookmark: (_) {},
        ),
      ),
    );

    await tester.pumpWidget(body(null));
    await tester.pumpAndSettle();
    expect(find.byType(AyahSelectionBar), findsNothing);

    // The page is already built and measured; a bookmark tap asks for this
    // ayah on the same page, and it must be selected without waiting for a
    // re-measure that never happens.
    await tester.pumpWidget(body(QcfSeed(location)));
    await tester.pumpAndSettle();
    expect(find.byType(AyahSelectionBar), findsOneWidget);
  });
}
