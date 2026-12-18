import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/khatwa_celebration.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The card holds **no per-frame layer**, and its first frame is never black.
///
/// Two independent proofs:
///
/// 1. the rendered subtree contains no `Opacity`, no `BackdropFilter` and no
///    `ClipRRect` — the three things that open a `saveLayer`;
/// 2. sampling the real pixels at t = 0, 50, 150, 300 and 650 ms finds no pure
///    black anywhere, while the card's own ground is present from the very
///    first frame.
///
/// The second one is what the owner actually saw: a 96×96 black square where
/// the ring belongs, for a frame or two.
void main() {
  const cardKey = Key('fx-frame');

  Widget host({
    ThemeData? theme,
    String title = 'حُذفت المجموعة',
    FxTone tone = FxTone.danger,
    bool confetti = false,
  }) => ProviderScope(
    child: MaterialApp(
      theme: theme ?? AppTheme.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: RepaintBoundary(
        key: cardKey,
        child: ColoredBox(
          // A ground that is neither the light card (white) nor the dark card
          // (the production dark card), so "the card is painted" is measurable
          // in both themes, and so "the scrim is transparent at t=0" cannot be
          // mistaken for "the card is missing".
          color: const Color(0xFF7F7F7F),
          // `KhatwaCelebration` is a `Positioned.fill`, so it must be a direct
          // child of the Stack.
          child: Stack(
            children: <Widget>[
              KhatwaCelebration(
                title: title,
                detail: 'لم يبقَ في هذه المجموعة أحد.',
                icon: LucideIcons.trash2,
                tone: tone,
                confetti: confetti,
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Future<ui.Image> capture(WidgetTester tester) async {
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(cardKey),
    );
    late ui.Image image;
    await tester.runAsync(() async {
      image = await boundary.toImage();
    });
    addTearDown(image.dispose);
    return image;
  }

  Future<Uint8List> rgba(WidgetTester tester, ui.Image image) async {
    late ByteData? data;
    await tester.runAsync(() async {
      data = await image.toByteData();
    });
    return data!.buffer.asUint8List();
  }

  /// The darkest pixel's channel sum, and how many pixels are the card ground.
  ({int darkest, int ground}) probe(Uint8List bytes, {required bool dark}) {
    // The card's own fill, read from the tokens it is painted with — the dark
    // set's card (the production dark card now, whatever it becomes
    // next) or the light set's white — so a palette change cannot silently
    // turn this probe into a test of nothing.
    final card = dark ? KhatwaTokens.dark.card : KhatwaTokens.light.card;
    final argb = card.toARGB32();
    final cardR = (argb >> 16) & 0xFF;
    final cardG = (argb >> 8) & 0xFF;
    final cardB = argb & 0xFF;
    var darkest = 255 * 3;
    var groundCount = 0;
    for (var i = 0; i + 3 < bytes.length; i += 4) {
      final r = bytes[i];
      final g = bytes[i + 1];
      final b = bytes[i + 2];
      final sum = r + g + b;
      if (sum < darkest) darkest = sum;
      if (r == cardR && g == cardG && b == cardB) groundCount++;
    }
    return (darkest: darkest, ground: groundCount);
  }

  testWidgets('the card tree holds no Opacity, BackdropFilter or ClipRRect', (
    tester,
  ) async {
    await tester.pumpWidget(host(confetti: true));
    await tester.pump(const Duration(milliseconds: 300));

    final within = find.descendant(
      of: find.byType(KhatwaCelebration),
      matching: find.byType(Opacity),
    );
    expect(within, findsNothing, reason: 'Opacity opens a saveLayer');

    final filters = find.descendant(
      of: find.byType(KhatwaCelebration),
      matching: find.byType(BackdropFilter),
    );
    expect(filters, findsNothing, reason: 'BackdropFilter opens a saveLayer');

    final clips = find.descendant(
      of: find.byType(KhatwaCelebration),
      matching: find.byType(ClipRRect),
    );
    expect(clips, findsNothing, reason: 'the confetti clips in its painter');

    expect(tester.takeException(), isNull);
  });

  for (final dark in <bool>[false, true]) {
    testWidgets('every frame is clean in ${dark ? 'dark' : 'light'} mode', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(360, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        host(theme: dark ? AppTheme.dark : AppTheme.light),
      );

      for (final ms in <int>[0, 50, 150, 300, 650]) {
        if (ms > 0) {
          await tester.pump(Duration(milliseconds: ms - 0));
        }
        final image = await capture(tester);
        final bytes = await rgba(tester, image);
        final result = probe(bytes, dark: dark);

        // A pure black pixel is the reported square. The card's ground is the
        // production dark card in dark mode, never black.
        expect(
          result.darkest,
          greaterThan(0),
          reason:
              'a black pixel at ${ms}ms in '
              '${dark ? 'dark' : 'light'} mode',
        );
        // …and the card is actually painted from the first frame.
        expect(
          result.ground,
          greaterThan(500),
          reason: 'the card ground must be there at ${ms}ms',
        );
      }

      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the success tone is clean on its first frame too', (
    tester,
  ) async {
    await tester.pumpWidget(host(tone: FxTone.success, title: 'أنهيت وردي'));
    final image = await capture(tester);
    final bytes = await rgba(tester, image);
    final result = probe(bytes, dark: false);
    expect(result.darkest, greaterThan(0));
    expect(result.ground, greaterThan(500));
    expect(tester.takeException(), isNull);
  });
}
