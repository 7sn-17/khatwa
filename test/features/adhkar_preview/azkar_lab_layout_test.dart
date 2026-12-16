import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_category_card.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_content.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_hero.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_screen.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_style.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Azkar Lab's layout rules: what the owner asked to see, held down.
void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('ar'));
  });

  Future<void> pumpLab(WidgetTester tester, {double width = 392.73}) async {
    tester.view.physicalSize = Size(width * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final dhikr = dailyDhikr(labDhikr(l10n), DateTime.now());
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const <LocalizationsDelegate<Object>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: LabScreen(
            scrollController: ScrollController(),
            categories: labCategories(l10n),
            dhikr: dhikr,
            onOpenDhikr: () {
              tester
                  .state<NavigatorState>(find.byType(Navigator))
                  .push(
                    MaterialPageRoute<void>(
                      builder: (context) => Scaffold(body: Text(dhikr.text)),
                    ),
                  );
            },
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the banner is wide, landscape and full bleed', (tester) async {
    await pumpLab(tester);
    final hero = find.byType(LabHero);
    final size = tester.getSize(hero);
    expect(size.width, closeTo(392.73, 1), reason: 'it touches both edges');
    expect(
      size.width / size.height,
      greaterThan(1.4),
      reason: 'a wide banner, never a square card',
    );
    // The title is inside the banner, with the supporting line under it.
    expect(find.text(l10n.adhkar), findsOneWidget);
    expect(find.text(l10n.adhkarHeroTagline), findsOneWidget);
    // The title is the dominant element of the banner.
    expect(
      tester.widget<Text>(find.text(l10n.adhkar)).style?.fontSize,
      greaterThan(40),
      reason: 'it must read as the page title, not a label',
    );
  });

  testWidgets('the ornament line spans the subtitle phrase, not the section', (
    tester,
  ) async {
    await pumpLab(tester);
    final phrase = tester.getRect(find.text(l10n.adhkarHeroTagline));
    final divider = tester.getRect(find.byKey(LabStyle.heroDividerKey));
    expect(divider.width, closeTo(phrase.width, 0.5));
  });

  testWidgets('the rotating remembrance is larger and still right-aligned', (
    tester,
  ) async {
    await pumpLab(tester);
    final pill = find.byKey(LabStyle.dhikrPillKey);
    final text = tester.widget<Text>(
      find.descendant(of: pill, matching: find.byType(Text)),
    );
    final dhikr = dailyDhikr(labDhikr(l10n), DateTime.now());
    expect(text.data, dhikrExcerpt(dhikr.text, maxChars: 46));
    expect(text.textAlign, TextAlign.start);
    expect(text.style?.fontSize, 13);
  });

  testWidgets(
    'the daily remembrance floats low in the banner, and is tappable',
    (tester) async {
      await pumpLab(tester);
      final heroBox = tester.getRect(find.byType(LabHero));
      final pill = find.byKey(LabStyle.dhikrPillKey);
      expect(
        pill,
        findsWidgets,
        reason: 'the daily remembrance is drawn, once',
      );
      final pillBox = tester.getRect(pill);
      expect(
        pillBox.center.dy,
        greaterThan(heroBox.center.dy),
        reason: 'at the bottom of the banner',
      );
      expect(
        pillBox.center.dx,
        greaterThan(heroBox.center.dx),
        reason: 'bottom-right of the banner, as asked',
      );

      await tester.tap(pill);
      await tester.pumpAndSettle();
      // The detail view carries the whole remembrance, not the excerpt.
      final dhikr = dailyDhikr(labDhikr(l10n), DateTime.now());
      expect(find.text(dhikr.text), findsOneWidget);
    },
  );

  testWidgets('six wide cards, minimal gaps, edge to edge', (tester) async {
    await pumpLab(tester);
    final cards = find.byType(LabCategoryCard);
    expect(cards, findsNWidgets(6));

    final first = tester.getRect(cards.at(0));
    final second = tester.getRect(cards.at(1));
    expect(first.width / first.height, greaterThan(1.1), reason: 'landscape');
    // RTL: the first card is the right-hand one, so the gap runs from its
    // left edge to the second card's right edge.
    expect(first.left - second.right, closeTo(LabStyle.gridGap, 0.5));
    expect(
      first.right,
      closeTo(392.73 - LabStyle.pageInset, 1),
      reason: 'the grid reaches the screen edge, RTL first on the right',
    );
  });

  testWidgets('the icon sits upper right, the words lower right', (
    tester,
  ) async {
    await pumpLab(tester);
    final cardFinder = find.byType(LabCategoryCard).first;
    final card = tester.getRect(cardFinder);

    // The disc is anchored to `start`, which is the physical right in RTL —
    // stated as the anchor it is, so the assertion cannot drift from the rule.
    final discAnchor = tester.widget<PositionedDirectional>(
      find
          .ancestor(
            of: find.byIcon(AdhkarIcons.morning),
            matching: find.byType(PositionedDirectional),
          )
          .first,
    );
    expect(discAnchor.start, isNotNull);
    expect(discAnchor.end, isNull, reason: 'start is the right in RTL');

    final disc = tester.getRect(find.byIcon(AdhkarIcons.morning));
    expect(disc.center.dy, lessThan(card.center.dy), reason: 'upper half');

    final title = tester.getRect(
      find.descendant(of: cardFinder, matching: find.text(l10n.adhkarMorning)),
    );
    // The words are start-aligned (the right, in RTL) in a box that reaches
    // the card's text inset — the glyphs sit on the right even though the box
    // is as wide as the card.
    expect(
      tester
          .widget<Text>(
            find.descendant(
              of: cardFinder,
              matching: find.text(l10n.adhkarMorning),
            ),
          )
          .textAlign,
      TextAlign.start,
    );
    expect(title.right, closeTo(card.right - 10, 1));
    expect(title.center.dy, greaterThan(card.center.dy), reason: 'lower half');
    expect(
      title.top,
      greaterThan(disc.bottom),
      reason: 'the words never reach the icon',
    );
  });

  testWidgets('every card carries a capsule bar with the count and the arrow', (
    tester,
  ) async {
    await pumpLab(tester);

    // The capsule: a decoration rounded by exactly half its height. Scoped to
    // the cards, because the hero's daily-remembrance capsule is one too.
    final capsules = tester
        .widgetList<Container>(
          find.descendant(
            of: find.byType(LabCategoryCard),
            matching: find.byType(Container),
          ),
        )
        .where(
          (container) =>
              container.constraints?.maxHeight == LabStyle.barHeight ||
              (container.decoration is BoxDecoration &&
                  (container.decoration! as BoxDecoration).borderRadius ==
                      BorderRadius.circular(LabStyle.barRadius)),
        );
    expect(capsules, hasLength(6));

    // The real count, and the arrow pointing right — never the RTL caret.
    expect(find.textContaining('15 ذكرًا'), findsOneWidget);
    expect(find.textContaining('20 دعاءً'), findsOneWidget);
    // The reference order, left to right: list mark, count, then the gold
    // button at the far right.
    final firstCard = find.byType(LabCategoryCard).first;
    final card = tester.getRect(firstCard);
    final icon = tester.getRect(
      find.descendant(of: firstCard, matching: find.byIcon(LabStyle.listIcon)),
    );
    final countText = tester.getRect(
      find.descendant(of: firstCard, matching: find.textContaining('15 ذكرًا')),
    );
    final arrow = tester.getRect(
      find.descendant(of: firstCard, matching: find.byIcon(Lu.chevronRight)),
    );
    expect(icon.center.dx, lessThan(countText.center.dx));
    expect(countText.center.dx, lessThan(arrow.center.dx));
    expect(icon.center.dx, lessThan(card.center.dx));
    expect(arrow.center.dx, greaterThan(card.right - 40));
    expect(icon.left, closeTo(card.left + LabStyle.barInset + 4, 1));
    expect(countText.left - icon.right, closeTo(6, 0.5));
    expect(find.byIcon(Lu.chevronRight), findsNWidgets(6));
  });

  testWidgets('the tab still holds one narrow phone', (tester) async {
    await pumpLab(tester, width: 320);
    expect(tester.takeException(), isNull);
    expect(find.byType(LabCategoryCard), findsNWidgets(6));
    expect(find.text(l10n.adhkar), findsOneWidget);
  });
}
