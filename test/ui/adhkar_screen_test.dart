import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_category_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_hero_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_screen.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Adhkar landing screen, held down where a widget test can: the heading is
/// the page's own title, the hero does **not** repeat it, the grid is two RTL
/// columns with الصباح first at the **right**, no count is invented, and a card
/// is a button only when it leads somewhere.
/// Every card footer strip filled with [color].
///
/// A strip is a `DecoratedBox` whose fill is the theme's strip colour, so this
/// is what proves the grid followed the mode.
Finder _stripsFilledWith(Color color) => find.descendant(
  of: find.byType(AdhkarCategoryCard),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is DecoratedBox &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).color == color,
  ),
);

void main() {
  /// Wraps a screen the way the app does (screen util, the Arabic
  /// localisations, the real theme, an RTL direction). [dark] pumps the Evening
  /// identity, so a test can prove the two modes differ.
  Widget app(
    Widget child, {
    TextScaler? textScaler,
    bool dark = false,
  }) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      // Exactly how `lib/app.dart` builds it: both themes present, the mode
      // chosen explicitly, so a dark pump cannot fall back to Material's own
      // default dark theme (which carries no Khatwa tokens).
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (context) {
          final data = MediaQuery.of(context);
          return MediaQuery(
            data: textScaler == null
                ? data
                : data.copyWith(textScaler: textScaler),
            child: Scaffold(body: child),
          );
        },
      ),
    ),
  );

  /// A viewport wide enough for the design's two columns and tall enough for
  /// all six cards, so nothing is lazily unbuilt when a test looks for it.
  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    TextScaler? textScaler,
    bool dark = false,
  }) async {
    tester.view.physicalSize = const Size(1178, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(screen, textScaler: textScaler, dark: dark));
    await tester.pump();
  }

  /// The asset behind an [Image], seeing through the decode-size wrapper
  /// `Image.asset(cacheWidth:)` puts around it.
  String assetNameOf(Image image) {
    Object provider = image.image;
    if (provider is ResizeImage) provider = provider.imageProvider;
    return (provider as AssetImage).assetName;
  }

  testWidgets('the heading, the hero, six cards and the reminder are all up', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );

    // The page title is the heading, and the hero does not repeat it.
    expect(find.text(l10n.adhkar), findsOneWidget);
    expect(find.text(l10n.adhkarHeroTagline), findsOneWidget);
    expect(find.text(l10n.adhkarHeroVerse), findsOneWidget);
    expect(find.text(l10n.adhkarHeroVerseSource), findsOneWidget);
    expect(find.text(l10n.adhkarCategoriesTitle), findsOneWidget);
    expect(find.byType(AdhkarCategoryCard), findsNWidgets(6));
    expect(find.text(l10n.adhkarReminder), findsOneWidget);

    // The six names, «الأدعية» spelled correctly and never «الأعية».
    expect(find.text(l10n.adhkarMorning), findsOneWidget);
    expect(find.text(l10n.adhkarEvening), findsOneWidget);
    expect(find.text(l10n.adhkarSleep), findsOneWidget);
    expect(find.text(l10n.adhkarAfterPrayer), findsOneWidget);
    expect(find.text(l10n.adhkarMisc), findsOneWidget);
    expect(find.text(l10n.adhkarDuas), findsOneWidget);
  });

  testWidgets('the heading is inside the banner, and nowhere else', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );

    // One «الأذكار» on the whole screen, and it is the hero's own line —
    // there is no second heading standing above the banner (owner,
    // 2026-12-16), and the supporting phrase is the banner's second line.
    expect(find.text(l10n.adhkar), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text(l10n.adhkar),
        matching: find.byType(AdhkarHeroCard),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.adhkarHeroTagline), findsOneWidget);
  });

  testWidgets('the hero shows the day or the night artwork, and nothing else', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );

    // The first image in the tree is the hero's.
    final hero = tester.widget<Image>(find.byType(Image).first);
    expect(
      assetNameOf(hero),
      anyOf(
        'assets/adhkar/adhkar_image_01.jpg',
        'assets/adhkar/adhkar_image_08.jpg',
      ),
    );
    // Six category artworks plus the hero.
    expect(find.byType(Image), findsNWidgets(7));
  });

  testWidgets('the grid is two RTL columns and الصباح is first, at the right', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );

    final cards = find.byType(AdhkarCategoryCard);
    final first = tester.getTopLeft(cards.at(0));
    final second = tester.getTopLeft(cards.at(1));
    final third = tester.getTopLeft(cards.at(2));

    expect(first.dy, second.dy, reason: 'the first two share the first row');
    expect(
      first.dx,
      greaterThan(second.dx),
      reason: 'RTL: the first card is the right-hand one',
    );
    expect(
      third.dy,
      greaterThan(first.dy),
      reason: 'a third card is a new row',
    );
  });

  testWidgets('a card darkens only its lower band, never the whole photo', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );
    final cards = find.byType(AdhkarCategoryCard);
    expect(cards, findsNWidgets(6));

    for (var index = 0; index < 6; index++) {
      final band = find.descendant(
        of: cards.at(index),
        matching: find.byType(FractionallySizedBox),
      );
      // One band per card, and it never reaches the top of the picture: the
      // photo above it keeps 100 % of its detail (owner, 2026-12-16).
      expect(band, findsOneWidget);
      expect(
        tester.widget<FractionallySizedBox>(band).heightFactor,
        lessThan(1),
        reason: 'upper image area: 100 % original visibility',
      );

      final gradients = tester
          .widgetList<DecoratedBox>(
            find.descendant(of: band, matching: find.byType(DecoratedBox)),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>()
          .map((decoration) => decoration.gradient)
          .whereType<LinearGradient>()
          .toList();

      // The owner's own gradient, anchored to the bottom: it starts from
      // nothing (so it protects the words, not the picture) and deepens
      // towards the card's bottom edge.
      final bottom = gradients.where((g) => g.begin == Alignment.topCenter);
      expect(bottom, hasLength(1));
      expect(bottom.single.colors.first.a, isZero);
      expect(
        bottom.single.colors.last.a,
        greaterThan(bottom.single.colors.first.a),
      );

      // And the hero's leading wash, which must fade out completely so it can
      // never tint the artwork as a whole.
      final leading = gradients.where((g) => g.begin is AlignmentDirectional);
      expect(leading, hasLength(1));
      expect(leading.single.colors.last.a, isZero);
    }
  });

  testWidgets('the Duas artwork is panned left, and the other crops stay', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );
    final cards = find.byType(AdhkarCategoryCard);

    Alignment cropOf(Finder card) =>
        tester
                .widget<Image>(
                  find.descendant(of: card, matching: find.byType(Image)),
                )
                .alignment
            as Alignment;

    // RTL order puts الأدعية last. Panning towards the frame's right edge
    // slides the picture left, so the raised hands settle in the card's left
    // half — a nudge, never a shove (owner, 2026-12-16).
    final duas = cropOf(cards.at(5));
    expect(duas.x, lessThan(0));
    expect(duas.x, greaterThan(-0.6));

    // Every other card keeps the crop its own artwork was framed with.
    expect(cropOf(cards.at(0)), const Alignment(-0.7, 0));
    expect(cropOf(cards.at(1)), const Alignment(-0.8, -0.4));
    expect(cropOf(cards.at(2)), const Alignment(-0.3, 0));
    expect(cropOf(cards.at(3)), const Alignment(-0.4, 0));
    expect(cropOf(cards.at(4)), Alignment.centerLeft);
  });

  testWidgets('the Morning strips are the sage, and no brown is left', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );
    // One rule for the whole grid — no per-card exception, and nothing warm
    // behind the words (owner, 2026-12-17).
    expect(_stripsFilledWith(KhatwaTokens.light.pri), findsNWidgets(6));
    expect(find.byIcon(AdhkarIcons.chevron), findsNWidgets(6));
  });

  testWidgets('the same strips turn deep green in the Evening theme', (
    tester,
  ) async {
    // A fresh pump: the helper's own `ScreenUtilInit` keeps its first build, so
    // a mode change needs a new tree rather than a re-pump of the same one.
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
      dark: true,
    );
    // First prove the pump really is the Evening theme — otherwise the two
    // assertions would be measuring one palette twice.
    expect(
      Theme.of(tester.element(find.byType(AdhkarCategoryCard).first))
          .brightness,
      Brightness.dark,
    );
    expect(_stripsFilledWith(KhatwaTokens.dark.card), findsNWidgets(6));
    expect(_stripsFilledWith(KhatwaTokens.light.pri), findsNothing);
    expect(find.byIcon(AdhkarIcons.chevron), findsNWidgets(6));
  });

  testWidgets('no count is invented, so the footer shows the chevron only', (
    tester,
  ) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );

    expect(find.byIcon(AdhkarIcons.chevron), findsNWidgets(6));
    // With no count the footer drops the list mark *and* the words: the
    // reference's numbers (15/15/14/12/20/18) appear nowhere.
    expect(find.byIcon(AdhkarIcons.count), findsNothing);
    expect(find.textContaining('ذكرًا'), findsNothing);
    expect(find.textContaining('دعاءً'), findsNothing);
  });

  testWidgets('cards are inert until they lead somewhere', (tester) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );
    // No destination: no ripple, no button role, no dead control.
    expect(find.byType(InkWell), findsNothing);

    final opened = <AdhkarCategoryId>[];
    await pumpScreen(
      tester,
      AdhkarScreen(
        scrollController: ScrollController(),
        onOpenCategory: opened.add,
      ),
    );
    expect(find.byType(InkWell), findsNWidgets(6));

    await tester.tap(find.byType(InkWell).first);
    await tester.pump();
    expect(opened, <AdhkarCategoryId>[AdhkarCategoryId.morning]);
  });

  testWidgets('«عرض الكل» is hidden until it has a destination', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
    );
    expect(find.text(l10n.adhkarViewAll), findsNothing);

    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController(), onViewAll: () {}),
    );
    expect(find.text(l10n.adhkarViewAll), findsOneWidget);
  });

  testWidgets('an empty category list states itself honestly', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('ar'));
    await pumpScreen(
      tester,
      AdhkarScreen(
        scrollController: ScrollController(),
        categories: const <AdhkarCategoryView>[],
      ),
    );

    expect(find.byType(AdhkarCategoryCard), findsNothing);
    expect(find.text(l10n.adhkarEmpty), findsOneWidget);
  });

  testWidgets('nothing overflows at a large text scale', (tester) async {
    await pumpScreen(
      tester,
      AdhkarScreen(scrollController: ScrollController()),
      textScaler: const TextScaler.linear(2),
    );

    expect(tester.takeException(), isNull);
    expect(find.byType(AdhkarCategoryCard), findsNWidgets(6));
  });
}
