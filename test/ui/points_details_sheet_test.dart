import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/data/repositories/ranking_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/ui/widgets/design/points_details_sheet.dart';
import 'package:khatwa/ui/widgets/design/points_sources_card.dart';
import 'package:material_ui/material_ui.dart';

class _FakeRankingRepository extends RankingRepository {
  _FakeRankingRepository({
    this.rewards = const <PointsRewardDetail>[],
    this.deductions = const <PointsDeductionDetail>[],
  });

  final List<PointsRewardDetail> rewards;
  final List<PointsDeductionDetail> deductions;
  final List<String> requestedPeriods = <String>[];

  @override
  Future<List<PointsRewardDetail>> fetchRewardDetails(String period) async {
    requestedPeriods.add('rewards:$period');
    return rewards;
  }

  @override
  Future<List<PointsDeductionDetail>> fetchDeductionDetails(
    String period,
  ) async {
    requestedPeriods.add('deductions:$period');
    return deductions;
  }
}

void main() {
  ProviderContainer containerFor(RankingRepository repository) {
    final container = ProviderContainer(
      overrides: [rankingRepositoryProvider.overrideWithValue(repository)],
    );
    addTearDown(container.dispose);
    return container;
  }

  Widget app(ProviderContainer container, Widget child) =>
      UncontrolledProviderScope(
        container: container,
        child: ScreenUtilInit(
          designSize: const Size(392.73, 800.73),
          splitScreenMode: true,
          builder: (context, _) => MaterialApp(
            theme: AppTheme.light,
            locale: const Locale('ar'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const <LocalizationsDelegate<Object>>[
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: child,
              ),
            ),
          ),
        ),
      );

  testWidgets(
    'rewards detail shows both types once with reason, date and sum',
    (tester) async {
      final repo = _FakeRankingRepository(
        rewards: <PointsRewardDetail>[
          PointsRewardDetail(
            id: 'khatmah:k1',
            kind: 'achievement',
            reason: 'khatmah',
            points: 100,
            earnedOn: DateTime(2026, 12, 31),
          ),
          PointsRewardDetail(
            id: 'weekly:2026-12-26',
            kind: 'encouragement',
            reason: 'full_week',
            points: 15,
            earnedOn: DateTime(2026, 12, 27),
          ),
          PointsRewardDetail(
            id: 'legacy:2026-12-20',
            kind: 'achievement',
            reason: 'legacy_speed',
            points: 5,
            earnedOn: DateTime(2026, 12, 20),
          ),
        ],
      );
      await tester.pumpWidget(
        app(
          containerFor(repo),
          const PointsRewardsDetailsSheet(period: PointsSourcesPeriod.all),
        ),
      );
      await tester.pumpAndSettle();
      final l10n = AppLocalizations.of(
        tester.element(find.byType(PointsRewardsDetailsSheet)),
      );
      expect(find.text(l10n.pointsRewardsDetailsTitle), findsOneWidget);
      expect(find.text(l10n.pointsRewardsAll), findsOneWidget);
      expect(find.text(l10n.pointsRewardsAchievement), findsOneWidget);
      expect(find.text(l10n.pointsRewardsEncouragement), findsOneWidget);
      expect(find.text(l10n.pointsRewardKhatmah), findsOneWidget);
      expect(find.text(l10n.pointsRewardFullWeek), findsOneWidget);
      expect(find.text(l10n.pointsRewardLegacySpeed), findsOneWidget);
      expect(find.text(l10n.pointsSourceRewards), findsNothing);
      expect(find.text(l10n.pointsAmount(100)), findsOneWidget);
      expect(find.text(l10n.pointsAmount(15)), findsOneWidget);
      expect(find.text(l10n.pointsAmount(5)), findsOneWidget);
      expect(find.text(l10n.pointsAmount(120)), findsOneWidget);
      expect(find.text('31/12/2026'), findsOneWidget);
      expect(find.text('27/12/2026'), findsOneWidget);
      expect(find.text('20/12/2026'), findsOneWidget);
      expect(repo.requestedPeriods, contains('rewards:all'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('deductions detail names every cause and sums to the total', (
    tester,
  ) async {
    final repo = _FakeRankingRepository(
      deductions: <PointsDeductionDetail>[
        PointsDeductionDetail(
          id: 1,
          kind: 'absence',
          reason: 'absence_penalty',
          points: -10,
          day: DateTime(2026, 12, 31),
        ),
        PointsDeductionDetail(
          id: 2,
          kind: 'freeze',
          reason: 'absence_penalty',
          points: -10,
          day: DateTime(2026, 12, 30),
        ),
        PointsDeductionDetail(
          id: 3,
          kind: 'adjustment',
          reason: 'تسوية رصيد',
          points: -5,
          day: DateTime(2026, 12, 29),
        ),
      ],
    );
    await tester.pumpWidget(
      app(
        containerFor(repo),
        const PointsDeductionsDetailsSheet(period: PointsSourcesPeriod.all),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsDeductionsDetailsSheet)),
    );
    expect(find.text(l10n.pointsDeductionsDetailsTitle), findsOneWidget);
    expect(find.text(l10n.pointsDeductionsAll), findsOneWidget);
    expect(find.text(l10n.pointsDeductionAbsence), findsOneWidget);
    expect(find.text(l10n.pointsDeductionFreeze), findsOneWidget);
    expect(find.text('تسوية رصيد'), findsOneWidget);
    expect(find.text(l10n.pointsLossAmount(10)), findsNWidgets(2));
    expect(find.text(l10n.pointsLossAmount(5)), findsOneWidget);
    expect(find.text(l10n.pointsLossAmount(25)), findsOneWidget);
    expect(find.textContaining('+−'), findsNothing);
    expect(find.textContaining('+-'), findsNothing);
    expect(find.text('31/12/2026'), findsOneWidget);
    expect(find.text('30/12/2026'), findsOneWidget);
    expect(find.text('29/12/2026'), findsOneWidget);
    expect(repo.requestedPeriods, contains('deductions:all'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('today detail asks the server for today only', (tester) async {
    final repo = _FakeRankingRepository();
    await tester.pumpWidget(
      app(
        containerFor(repo),
        const PointsDeductionsDetailsSheet(period: PointsSourcesPeriod.today),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(PointsDeductionsDetailsSheet)),
    );
    expect(find.text(l10n.pointsDeductionsToday), findsOneWidget);
    expect(find.text(l10n.pointsDeductionsEmpty), findsOneWidget);
    expect(repo.requestedPeriods, contains('deductions:today'));
    expect(tester.takeException(), isNull);
  });
}
