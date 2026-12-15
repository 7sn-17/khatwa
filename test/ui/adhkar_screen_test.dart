import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_category_card.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_screen.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Adhkar landing screen, held down where a widget test can: the heading is
/// the page's own title, the hero does **not** repeat it, the grid is two RTL
/// columns with الصباح first at the **right**, no count is invented, and a card
/// is a button only when it leads somewhere.
void main() {
  /// Wraps a screen the way the app does (screen util, the Arabic
  /// localisations, the real theme, an RTL direction).
  Widget app(Widget child, {TextScaler? textScaler}) => ScreenUtilInit(
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: AppTheme.light,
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
  }) async {
    tester.view.physicalSize = const Size(1178, 4800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(app(screen, textScaler: textScaler));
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
