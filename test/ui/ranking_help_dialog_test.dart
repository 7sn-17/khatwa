import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/ranking_help_dialog.dart';
import 'package:material_ui/material_ui.dart';

/// «كيف يُحسب الترتيب؟» — the five boards, explained (owner, 2026-12-13).
///
/// The modal replaced the invitation-only help sheet: the «؟» now sits in the
/// screen's header and explains the whole board set, so all five must be named
/// and each must carry its own sentence — in light and in dark, on a small
/// screen, at a large text scale (the body scrolls instead of overflowing).
void main() {
  Widget app({
    required ThemeData theme,
    TextScaler textScaler = TextScaler.noScaling,
  }) => ScreenUtilInit(
    // The window's primary button is `KhatwaButton`, which scales through
    // `ScreenUtil`; without this wrapper it throws a LateInitializationError.
    designSize: const Size(392.73, 800.73),
    splitScreenMode: true,
    builder: (context, _) => MaterialApp(
      theme: theme,
      locale: const Locale('ar'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const <LocalizationsDelegate<Object>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: const Scaffold(body: Center(child: RankingHelpDialog())),
    ),
  );

  testWidgets('it names all five boards, each with its own sentence', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RankingHelpDialog)),
    );
    expect(find.text(l10n.rankingHelpTitle), findsOneWidget);
    expect(find.text(l10n.rankingHelpIntro), findsOneWidget);

    for (final title in <String>[
      l10n.globalSortTotalPoints,
      l10n.globalSortKhatmahs,
      l10n.globalSortPeriodic,
      l10n.streak,
      l10n.globalSortInvitations,
    ]) {
      expect(find.text(title), findsOneWidget, reason: 'the board: $title');
    }
    for (final detail in <String>[
      l10n.rankingHelpTotalDetail,
      l10n.rankingHelpKhatmahsDetail,
      l10n.rankingHelpPeriodicDetail,
      l10n.rankingHelpStreakDetail,
      l10n.rankingHelpInvitesDetail,
    ]) {
      expect(find.text(detail), findsOneWidget);
    }
    // The tie rule is stated, not implied.
    expect(find.text(l10n.rankingHelpFootnote), findsOneWidget);
  });

  testWidgets('it answers where the points come from, source by source', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RankingHelpDialog)),
    );
    // The question the screen actually raises — «من أين جاءت هذه النقاط؟» — is
    // answered before the boards are described: every source, its value, the
    // day's range, and the two things that pay nothing.
    expect(find.text(l10n.rankingHelpPointsTitle), findsOneWidget);
    expect(find.text(l10n.rankingHelpPointsIntro), findsOneWidget);
    for (final (label, value) in <(String, String)>[
      (l10n.rankingHelpPointFinish, l10n.rankingHelpPointFinishValue),
      (l10n.rankingHelpPointPages, l10n.rankingHelpPointPagesValue),
      (l10n.rankingHelpPointEarly, l10n.rankingHelpPointEarlyValue),
      (l10n.rankingHelpPointOrder, l10n.rankingHelpPointOrderValue),
      (l10n.rankingHelpPointMazayada, l10n.rankingHelpPointMazayadaValue),
      (l10n.rankingHelpPointBacklog, l10n.rankingHelpPointBacklogValue),
    ]) {
      expect(find.text(label), findsOneWidget, reason: 'the source: $label');
      expect(find.text(value), findsOneWidget, reason: 'its value: $value');
    }
    expect(find.text(l10n.rankingHelpPointsTotal), findsOneWidget);
    expect(find.text(l10n.rankingHelpPointsNote), findsOneWidget);
    // The boards keep their own heading, and the tie rule its own.
    expect(find.text(l10n.rankingHelpBoardsTitle), findsOneWidget);
    expect(find.text(l10n.rankingHelpTieTitle), findsOneWidget);
  });

  testWidgets('its body scrolls, so a long explanation never overflows', (
    tester,
  ) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();

    expect(find.byType(SingleChildScrollView), findsOneWidget);
  });

  testWidgets('it draws in dark mode, small screen, large text', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 568)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      app(theme: AppTheme.dark, textScaler: const TextScaler.linear(1.7)),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      find.text(
        AppLocalizations.of(tester.element(find.byType(RankingHelpDialog)))
            .rankingHelpTitle,
      ),
      findsOneWidget,
    );
  });
}
