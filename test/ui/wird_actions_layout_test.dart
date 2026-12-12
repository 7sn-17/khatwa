import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/wird_actions.dart';
import 'package:material_ui/material_ui.dart';

/// A finished wird with a placed-but-unconfirmed bid — the state that draws the
/// thanks box beside «أنهيت مزايدتي».
TodayWirdView _bidPendingView() => const TodayWirdView(
  group: UiGroup(
    id: 'g1',
    name: 'معًا نختم.',
    memberCount: 5,
    pagesPerDay: 2,
    privacy: GroupPrivacy.privateByCode,
    iconName: 'book-open',
    color: Color(0xFF12685A),
  ),
  fromPage: 1,
  toPage: 2,
  surahName: 'الفاتحة',
  personalStreak: 3,
  groupStreak: 5,
  finished: true,
  weekDays: <bool>[true, true, true, true, true, true, true],
  weekStates: <WeekDayState>[
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.done,
    WeekDayState.today,
  ],
  notFinished: <UiMember>[],
  bidders: <UiBidder>[],
  bidPages: 3,
);

Widget _harness(
  TodayWirdView view, {
  required double width,
  double textScale = 1,
}) => MaterialApp(
  locale: const Locale('ar'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context)
          .copyWith(textScaler: TextScaler.linear(textScale)),
      child: Scaffold(
        body: Center(
          child: SizedBox(
            width: width,
            child: WirdActionBlock(
              view: view,
              finished: true,
              undoing: false,
              finishingBid: false,
              biddingOn: true,
              onFinish: () {},
              onUndo: () {},
              onBid: () {},
              onFinishBid: () {},
              onReadNow: () {},
            ),
          ),
        ),
      ),
    ),
  ),
);

/// Whether «أنهيت مزايدتي» sits on its own row under the completion box.
bool _stepIsBelow(WidgetTester tester) {
  final step = find.byKey(const ValueKey<String>('finishBid'));
  final undo = find.byKey(const ValueKey<String>('undo'));
  return tester.getTopLeft(step).dy >= tester.getBottomLeft(undo).dy;
}

void main() {
  testWidgets('a narrow card gives the completion label the row', (
    tester,
  ) async {
    await tester.pumpWidget(_harness(_bidPendingView(), width: 300));
    await tester.pumpAndSettle();

    // The step is under the thanks box, so «أنهيت وردك» keeps a readable
    // width instead of collapsing into a letter-wide column.
    expect(_stepIsBelow(tester), isTrue);
    expect(find.text('أنهيت وردك'), findsOneWidget);
  });

  testWidgets('a wide card keeps them side by side', (tester) async {
    await tester.pumpWidget(_harness(_bidPendingView(), width: 900));
    await tester.pumpAndSettle();

    expect(_stepIsBelow(tester), isFalse);
  });

  testWidgets('large system text moves the step to its own row', (
    tester,
  ) async {
    // The same width fits at 1.0x but not at 2.0x: the decision is measured
    // with the member's own text scale, not a fixed breakpoint.
    await tester.pumpWidget(_harness(_bidPendingView(), width: 900));
    await tester.pumpAndSettle();
    expect(_stepIsBelow(tester), isFalse);

    await tester.pumpWidget(
      _harness(_bidPendingView(), width: 900, textScale: 2),
    );
    await tester.pumpAndSettle();
    expect(_stepIsBelow(tester), isTrue);
  });
}
