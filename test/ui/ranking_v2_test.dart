import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/design/badge_celebration.dart';
import 'package:khatwa/ui/widgets/design/badge_stats_grid.dart';
import 'package:khatwa/ui/widgets/design/badges.dart';
import 'package:khatwa/ui/widgets/design/points_sources_card.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget app(Widget home, {bool dark = false, TextScaler? scaler}) =>
      ScreenUtilInit(
        designSize: const Size(392.73, 800.73),
        splitScreenMode: true,
        builder: (context, _) => MaterialApp(
          theme: dark ? AppTheme.dark : AppTheme.light,
          locale: const Locale('ar'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const <LocalizationsDelegate<Object>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: scaler ?? TextScaler.noScaling),
            child: child!,
          ),
          home: home,
        ),
      );

  test('the badge catalog has all 16 unique approved badges', () {
    expect(KhatwaBadges.all, hasLength(16));
    expect(KhatwaBadges.all.map((b) => b.id).toSet(), hasLength(16));
    expect(KhatwaBadges.ofKind(BadgeKind.season), hasLength(5));
    expect(KhatwaBadges.ofKind(BadgeKind.allTime), hasLength(1));
    expect(KhatwaBadges.ofKind(BadgeKind.achievement), hasLength(10));
    for (final badge in KhatwaBadges.all) {
      expect(badge.name, isNotEmpty);
      expect(badge.description, isNotEmpty);
      expect(badge.metal, hasLength(4));
    }
    expect(KhatwaBadges.byId('khatwa_leader').shape, MedalShape.star);
    expect(KhatwaBadges.byId('streak_100').metal, MedalMetal.royal);
    expect(KhatwaBadges.byId('streak_30').metal, MedalMetal.emerald);
    expect(KhatwaBadges.byId('top_ten').metal, MedalMetal.bronze);
  });

  testWidgets('medal artwork builds in light and dark without errors', (
    tester,
  ) async {
    for (final dark in <bool>[false, true]) {
      await tester.pumpWidget(
        app(
          Scaffold(
            body: SingleChildScrollView(
              child: Wrap(
                children: [
                  for (final badge in KhatwaBadges.all)
                    BadgeMedal(
                      badge,
                      size: 60,
                      locked: badge.kind == BadgeKind.season,
                    ),
                ],
              ),
            ),
          ),
          dark: dark,
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('points source card names every source and deductions', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const Scaffold(
          body: SingleChildScrollView(
            child: PointsSourcesCard(
              sources: PointsSources(
                wird: 40,
                extra: 15,
                adhkar: 30,
                streak: 10,
                rewards: 18,
                total: 107,
                backlog: 4,
                morning: 10,
                evening: 10,
                sleep: 5,
                afterPrayer: 5,
                weekly: 15,
                invitations: 3,
                losses: -10,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsSourcesCard)),
    );
    expect(find.text(l10n.pointsSourcesTitle), findsOneWidget);
    for (final label in <String>[
      l10n.pointsSourceWird,
      l10n.pointsSourceExtra,
      l10n.pointsSourceBacklog,
      l10n.pointsSourceMorning,
      l10n.pointsSourceEvening,
      l10n.pointsSourceSleep,
      l10n.pointsSourceAfterPrayer,
      l10n.pointsSourceStreak,
      l10n.pointsSourceRewards,
      l10n.pointsSourceInvitations,
      l10n.pointsSourceLosses,
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text(l10n.pointsAmount(107)), findsOneWidget);
    expect(find.text(l10n.pointsSourceWaking), findsNothing);
    expect(find.text(l10n.pointsSourceAdjustments), findsNothing);
  });

  testWidgets('zero rows never render and rewards/deductions are tappable', (
    tester,
  ) async {
    var rewardsTapped = 0;
    var deductionsTapped = 0;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(
            child: PointsSourcesCard(
              period: PointsSourcesPeriod.today,
              onRewardsTap: () => rewardsTapped++,
              onDeductionsTap: () => deductionsTapped++,
              sources: const PointsSources(
                wird: 12,
                extra: 0,
                adhkar: 0,
                streak: 0,
                rewards: 15,
                weekly: 15,
                total: 17,
                losses: -10,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsSourcesCard)),
    );
    expect(find.text(l10n.pointsSourceWird), findsOneWidget);
    expect(find.text(l10n.pointsSourceRewards), findsOneWidget);
    expect(find.text(l10n.pointsSourceLosses), findsOneWidget);
    for (final label in <String>[
      l10n.pointsSourceExtra,
      l10n.pointsSourceBacklog,
      l10n.pointsSourceMorning,
      l10n.pointsSourceEvening,
      l10n.pointsSourceSleep,
      l10n.pointsSourceAfterPrayer,
      l10n.pointsSourceWaking,
      l10n.pointsSourceStreak,
      l10n.pointsSourceInvitations,
      l10n.pointsSourceAdjustments,
      l10n.pointsSourceLegacy,
    ]) {
      expect(find.text(label), findsNothing, reason: label);
    }
    expect(find.text(l10n.pointsLossAmount(10)), findsOneWidget);
    expect(find.textContaining('+−'), findsNothing);
    expect(find.textContaining('+-'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('points-source-rewards')));
    await tester.pump();
    expect(rewardsTapped, 1);
    await tester.tap(find.byKey(const ValueKey('points-source-losses')));
    await tester.pump();
    expect(deductionsTapped, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('points source card switches between daily and all-time', (
    tester,
  ) async {
    var period = PointsSourcesPeriod.today;
    await tester.pumpWidget(
      app(
        Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: PointsSourcesCard(
                sources: period == PointsSourcesPeriod.today
                    ? const PointsSources(
                        wird: 10,
                        extra: 5,
                        adhkar: 5,
                        streak: 2,
                        rewards: 3,
                        total: 25,
                      )
                    : const PointsSources(
                        wird: 50,
                        extra: 15,
                        adhkar: 25,
                        streak: 10,
                        rewards: 30,
                        total: 130,
                      ),
                period: period,
                onPeriodChanged: (value) => setState(() => period = value),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsSourcesCard)),
    );
    expect(find.text(l10n.pointsPeriodToday), findsOneWidget);
    expect(find.text(l10n.pointsPeriodAll), findsOneWidget);
    expect(find.text(l10n.pointsAmount(25)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('points-period-all')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.pointsAmount(130)), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('points-period-today')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.pointsAmount(25)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a zero-point day shows the gentle empty state', (tester) async {
    await tester.pumpWidget(
      app(
        const Scaffold(
          body: SingleChildScrollView(
            child: PointsSourcesCard(
              period: PointsSourcesPeriod.today,
              sources: PointsSources(
                wird: 0,
                extra: 0,
                adhkar: 0,
                streak: 0,
                rewards: 0,
                total: 0,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsSourcesCard)),
    );
    expect(find.text(l10n.pointsEmpty), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('statistics badge groups show locked state and progress', (
    tester,
  ) async {
    final stats = <BadgeProgressData>[
      for (final b in KhatwaBadges.all)
        BadgeProgressData(
          badgeId: b.id,
          earned: b.id == 'first_khatmah',
          count: b.id == 'champion_week' ? 2 : 1,
          current: false,
          progress: b.id == 'streak_90'
              ? 44
              : b.id == 'first_khatmah'
              ? 1
              : 0,
          target: b.id == 'streak_90'
              ? 90
              : b.id == 'first_khatmah'
              ? 1
              : null,
        ),
    ];
    tester.view
      ..physicalSize = const Size(392.73, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        Scaffold(
          body: SingleChildScrollView(child: BadgeStatsGroups(stats: stats)),
        ),
      ),
    );
    await tester.pump();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(BadgeStatsGroups)),
    );
    expect(find.text(l10n.statsBadgesSeasons), findsOneWidget);
    expect(find.text(l10n.statsBadgesAllTime), findsOneWidget);
    expect(find.text(l10n.statsBadgesAchievements), findsOneWidget);
    expect(find.text(l10n.statsBadgeProgress(44, 90)), findsOneWidget);
    expect(find.text(l10n.statsBadgeLocked), findsWidgets);
    expect(find.text(l10n.statsBadgeEarned), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('badge celebration uses a plain dim and respects reduce motion', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var dismissed = false;
    await tester.pumpWidget(
      app(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: BadgeCelebration(
            badge: KhatwaBadges.byId('streak_30'),
            reason: 'ثلاثون يوماً من الورد المتواصل',
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('شارة جديدة'), findsOneWidget);
    expect(find.text('ثبات 30'), findsOneWidget);
    expect(find.textContaining('ثلاثون يوماً'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BadgeCelebration),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
    await tester.tap(find.text('الحمد لله'));
    expect(dismissed, isTrue);
  });

  testWidgets('badge celebration stops completely after its entrance', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(360, 720)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      app(
        BadgeCelebration(
          badge: KhatwaBadges.byId('streak_30'),
          reason: 'ثلاثون يوماً من الورد المتواصل',
          onDismiss: () {},
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final moving = tester
        .widget<Transform>(
          find.byKey(const ValueKey('badge-celebration-motion')),
        )
        .transform
        .getTranslation()
        .y;
    expect(moving, greaterThan(0));

    await tester.pump(const Duration(milliseconds: 1500));
    final settled = tester
        .widget<Transform>(
          find.byKey(const ValueKey('badge-celebration-motion')),
        )
        .transform
        .getTranslation()
        .y;
    await tester.pump(const Duration(seconds: 2));
    final later = tester
        .widget<Transform>(
          find.byKey(const ValueKey('badge-celebration-motion')),
        )
        .transform
        .getTranslation()
        .y;
    expect(later, settled);
    expect(settled, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
