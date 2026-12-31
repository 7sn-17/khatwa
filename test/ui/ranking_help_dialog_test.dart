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

void main() {
  Widget app({
    required ThemeData theme,
    TextScaler textScaler = TextScaler.noScaling,
  }) => ScreenUtilInit(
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

  testWidgets('points tab explains the new economy in full', (tester) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(RankingHelpDialog)),
    );
    expect(find.text(l10n.rankingHelpTitle), findsOneWidget);
    expect(find.text(l10n.rankingHelpTabPoints), findsOneWidget);
    expect(find.text(l10n.rankingHelpTabBoards), findsOneWidget);
    expect(find.text(l10n.rankingHelpMaxDaily), findsOneWidget);
    expect(find.text(l10n.rankingHelpMaxDailyLabel), findsOneWidget);
    for (final heading in <String>[
      l10n.rankingHelpWirdTitle,
      l10n.rankingHelpWirdCap,
      l10n.rankingHelpExtraTitle,
      l10n.rankingHelpAdhkarTitle,
      l10n.rankingHelpStreakPointsTitle,
      l10n.rankingHelpRewardsTitle,
      l10n.rankingHelpFairnessTitle,
    ]) {
      expect(find.text(heading), findsWidgets, reason: heading);
    }
    for (final value in <String>[
      l10n.rankingHelpWirdPageValue,
      l10n.rankingHelpPointBacklogValue,
      l10n.rankingHelpExtraPageValue,
      l10n.rankingHelpAdhkarMorningValue,
      l10n.rankingHelpAdhkarEveningValue,
      l10n.rankingHelpAdhkarSleepValue,
      l10n.rankingHelpAdhkarAfterPrayerValue,
      l10n.rankingHelpStreakPointValue,
      l10n.rankingHelpRewardWeekValue,
      l10n.rankingHelpRewardKhatmahValue,
      l10n.rankingHelpFairPageValue,
      l10n.rankingHelpFairOnceValue,
      l10n.rankingHelpFairFreezeValue,
      l10n.rankingHelpFairTieValue,
    ]) {
      expect(find.text(value), findsOneWidget, reason: value);
    }
  });

  testWidgets('classifications tab names the five boards', (tester) async {
    await tester.pumpWidget(app(theme: AppTheme.light));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(RankingHelpDialog)),
    );
    await tester.tap(find.text(l10n.rankingHelpTabBoards));
    await tester.pumpAndSettle();
    for (final title in <String>[
      l10n.rankPages,
      l10n.rankPoints,
      l10n.rankKhatmahs,
      l10n.streak,
      l10n.globalSortInvitations,
    ]) {
      expect(find.text(title), findsWidgets, reason: title);
    }
    for (final detail in <String>[
      l10n.rankingHelpPagesDetail,
      l10n.rankingHelpPointsDetail,
      l10n.rankingHelpKhatmahsNewDetail,
      l10n.rankingHelpStreakNewDetail,
      l10n.rankingHelpInvitesNewDetail,
      l10n.rankingHelpMovementDetail,
    ]) {
      expect(find.text(detail), findsOneWidget, reason: detail);
    }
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
      app(theme: AppTheme.dark, textScaler: const TextScaler.linear(1.5)),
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
