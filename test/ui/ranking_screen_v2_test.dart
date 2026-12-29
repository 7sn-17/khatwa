import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/models/ranking_board.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:khatwa/data/repositories/ranking_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/ui/screens/ranking/ranking_screen.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeProfileRepository extends ProfileRepository {
  _FakeProfileRepository(this.name);

  final String name;

  @override
  Future<Profile?> fetchProfile(String userId) async =>
      Profile(id: userId, displayName: name);

  @override
  Future<Map<String, List<VerificationBadgeTier>>>
  fetchVerificationBadges() async =>
      const <String, List<VerificationBadgeTier>>{};
}

class _FakeRankingRepository extends RankingRepository {
  _FakeRankingRepository({this.rows = const {}, this.positions = const {}});

  final Map<(RankingClassification, RankingPeriod), List<RankingBoardRow>> rows;
  final Map<(RankingClassification, RankingPeriod), RankingPosition> positions;

  @override
  Future<List<RankingBoardRow>> fetchBoard({
    required RankingClassification classification,
    required RankingPeriod period,
    int limit = 100,
  }) async => rows[(classification, period)] ?? const <RankingBoardRow>[];

  @override
  Future<RankingPosition?> fetchPosition({
    required RankingClassification classification,
    required RankingPeriod period,
  }) async => positions[(classification, period)];

  @override
  Future<RankingClock?> fetchClock(RankingPeriod period) async => RankingClock(
    serverNow: DateTime(2026, 12, 25, 10),
    daysLeft: 3,
    seasonStart: DateTime(2026, 12, 19),
    seasonEnd: DateTime(2026, 12, 25),
    seasonEndAt: DateTime(2026, 12, 26),
  );
}

RankingBoardRow _row({
  required String id,
  required String name,
  required int place,
  required int value,
  bool isMe = false,
}) => RankingBoardRow(
  userId: id,
  displayName: name,
  place: place,
  value: value,
  movement: 0,
  activeDays: 5,
  pages: value,
  isMe: isMe,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
  });

  Future<void> pumpRanking(
    WidgetTester tester, {
    required _FakeRankingRepository repository,
    String myName = 'أنا',
    TextScaler textScaler = TextScaler.noScaling,
    bool reduceMotion = true,
  }) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    tester.view
      ..physicalSize = const Size(392.73, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          rankingRepositoryProvider.overrideWithValue(repository),
          accountUserProvider.overrideWithValue((
            id: 'me',
            name: myName,
            avatarUrl: null,
            email: null,
          )),
          profileRepositoryProvider.overrideWithValue(
            _FakeProfileRepository(myName),
          ),
          sharedPreferencesProvider.overrideWithValue(preferences),
        ],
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
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: textScaler,
                disableAnimations: reduceMotion,
              ),
              child: child!,
            ),
            home: RankingScreen(scrollController: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  AppLocalizations l10nOf(WidgetTester tester) =>
      AppLocalizations.of(tester.element(find.byType(Scaffold).first));

  String myRankValue(WidgetTester tester) => tester
      .widget<Text>(
        find.descendant(
          of: find.byKey(const ValueKey('my-rank-value')),
          matching: find.byType(Text),
        ),
      )
      .data!;

  testWidgets('chips read points, pages, khatmahs, streak, invitations', (
    tester,
  ) async {
    await pumpRanking(tester, repository: _FakeRankingRepository());
    final l10n = l10nOf(tester);
    final labels = <String>[
      l10n.rankPoints,
      l10n.rankPages,
      l10n.rankKhatmahs,
      l10n.streak,
      l10n.globalSortInvitations,
    ];
    final xs = <double>[
      for (final label in labels) tester.getCenter(find.text(label)).dx,
    ];
    // The row is RTL: the first chip is the rightmost one.
    for (var i = 1; i < xs.length; i++) {
      expect(
        xs[i - 1],
        greaterThan(xs[i]),
        reason: '${labels[i - 1]} must come before ${labels[i]}',
      );
    }
  });

  testWidgets('empty-state copy matches the selected classification', (
    tester,
  ) async {
    await pumpRanking(tester, repository: _FakeRankingRepository());
    final l10n = l10nOf(tester);
    expect(find.text(l10n.rankEmptyPoints), findsOneWidget);

    for (final (label, detail) in <(String, String)>[
      (l10n.rankPages, l10n.rankEmptyPages),
      (l10n.rankKhatmahs, l10n.rankEmptyKhatmahs),
      (l10n.streak, l10n.rankEmptyStreak),
      (l10n.globalSortInvitations, l10n.rankEmptyInvitations),
    ]) {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text(detail), findsOneWidget, reason: label);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('one-person board still uses the podium design', (tester) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'solo', name: 'Solo Reader', place: 1, value: 300),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 0,
          participants: 1,
          activeDays: 0,
          pages: 0,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final l10n = l10nOf(tester);
    expect(find.text('Solo Reader'), findsOneWidget);
    expect(find.byIcon(LucideIcons.crown), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
    expect(find.text(l10n.rankUnitPoints), findsOneWidget);
    expect(find.byIcon(LucideIcons.star), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('my-rank value and icon follow the selected classification', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.pages, RankingPeriod.allTime): [
          _row(id: 'a', name: 'A', place: 1, value: 90),
        ],
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'a', name: 'A', place: 1, value: 130),
        ],
        (RankingClassification.streak, RankingPeriod.allTime): [
          _row(id: 'a', name: 'A', place: 1, value: 14),
        ],
      },
      positions: {
        (
          RankingClassification.pages,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 2,
          value: 300,
          participants: 2,
          activeDays: 3,
          pages: 300,
        ),
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 2,
          value: 120,
          participants: 2,
          activeDays: 3,
          pages: 80,
        ),
        (
          RankingClassification.streak,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 7,
          participants: 2,
          activeDays: 5,
          pages: 100,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final l10n = l10nOf(tester);

    expect(myRankValue(tester), '120');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('my-rank-value')),
        matching: find.byIcon(LucideIcons.star),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text(l10n.rankPages));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.rankPages));
    await tester.pumpAndSettle();
    expect(myRankValue(tester), '300');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('my-rank-value')),
        matching: find.byIcon(LucideIcons.fileText),
      ),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text(l10n.streak));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.streak));
    await tester.pumpAndSettle();
    expect(myRankValue(tester), '7');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('my-rank-value')),
        matching: find.byIcon(LucideIcons.flame),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('long Arabic and Latin names fit at a large text scale', (
    tester,
  ) async {
    const latinPodium = 'Alexandria Bartholomew Farah';
    const arabicPodium = 'عبد الرحمن محمد الأنصاري';
    const latinRow = 'Farah Mohammed Alabdullah';
    const myLongName = 'أنا عبد الرحمن محمد الأنصاري';
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'l1', name: latinPodium, place: 1, value: 500),
          _row(id: 'l2', name: arabicPodium, place: 2, value: 420),
          _row(id: 'l3', name: 'Short', place: 3, value: 200),
          _row(id: 'l4', name: latinRow, place: 4, value: 120),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 4,
          value: 120,
          participants: 4,
          activeDays: 4,
          pages: 120,
        ),
      },
    );
    await pumpRanking(
      tester,
      repository: repository,
      myName: myLongName,
      textScaler: const TextScaler.linear(1.6),
    );

    for (final name in <String>[
      latinPodium,
      arabicPodium,
      latinRow,
      myLongName,
    ]) {
      final text = tester.widget<Text>(find.text(name));
      expect(text.maxLines, lessThanOrEqualTo(2), reason: name);
      expect(text.overflow, TextOverflow.ellipsis, reason: name);
      expect(text.style?.fontSize, isNotNull, reason: name);
    }
    expect(
      tester.widget<Text>(find.text(latinPodium)).style!.fontSize,
      lessThan(16),
    );
    expect(
      tester.widget<Text>(find.text(latinRow)).style!.fontSize,
      lessThan(15.5),
    );
    expect(
      tester.widget<Text>(find.text(myLongName)).style!.fontSize,
      lessThanOrEqualTo(12.5),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('tied podium groups three avatars and opens the tied sheet', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'a', name: 'أحمد', place: 1, value: 100),
          _row(id: 'b', name: 'باسم', place: 1, value: 100),
          _row(id: 'c', name: 'كريم', place: 1, value: 100),
          _row(id: 'd', name: 'رابع', place: 4, value: 50),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 100,
          participants: 1,
          activeDays: 5,
          pages: 100,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final l10n = l10nOf(tester);
    // Tied podium members show avatars only, never their names.
    expect(find.text('أحمد'), findsNothing);
    expect(find.text('باسم'), findsNothing);
    expect(find.text('كريم'), findsNothing);
    expect(find.text('رابع'), findsOneWidget);
    expect(find.byKey(const ValueKey('podium_avatar_a')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('podium_avatar_a')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.rankTiedTitle(1)), findsOneWidget);
    expect(find.text(l10n.rankTiedHint), findsOneWidget);
    expect(find.text('أحمد'), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_a')), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_b')), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_c')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the gold you badge appears only in the my-rank card', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'me', name: 'أنا', place: 1, value: 120, isMe: true),
          _row(id: 'other', name: 'غيري', place: 2, value: 80),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 120,
          participants: 2,
          activeDays: 5,
          pages: 120,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final l10n = l10nOf(tester);
    expect(
      find.byKey(const ValueKey<String>('ranking_you_pill')),
      findsNothing,
    );
    expect(find.text(l10n.rankingYouBadge), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tied podium avatars keep the visual order first-second-third', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'a', name: 'أول', place: 1, value: 100),
          _row(id: 'b', name: 'ثاني', place: 1, value: 100),
          _row(id: 'c', name: 'ثالث', place: 1, value: 100),
          _row(id: 'd', name: 'رابع', place: 2, value: 80),
          _row(id: 'e', name: 'خامس', place: 3, value: 70),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 100,
          participants: 5,
          activeDays: 5,
          pages: 100,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final first = tester
        .getCenter(find.byKey(const ValueKey<String>('podium_avatar_a')))
        .dy;
    final second = tester
        .getCenter(find.byKey(const ValueKey<String>('podium_avatar_d')))
        .dy;
    final third = tester
        .getCenter(find.byKey(const ValueKey<String>('podium_avatar_e')))
        .dy;
    expect(first, lessThanOrEqualTo(second + 0.5));
    expect(second, lessThan(third));
    expect(tester.takeException(), isNull);
  });

  testWidgets('ties on the second step hide names and open the tied sheet', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'a', name: 'أول', place: 1, value: 100),
          _row(id: 'b', name: 'ثاني', place: 2, value: 80),
          _row(id: 'c', name: 'ثالث', place: 2, value: 80),
          _row(id: 'd', name: 'رابع', place: 2, value: 80),
          _row(id: 'e', name: 'خامس', place: 3, value: 70),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 100,
          participants: 5,
          activeDays: 5,
          pages: 100,
        ),
      },
    );
    await pumpRanking(tester, repository: repository);
    final l10n = l10nOf(tester);
    expect(find.text('ثاني'), findsNothing);
    expect(find.text('ثالث'), findsNothing);
    expect(find.text('رابع'), findsNothing);
    expect(find.text('خامس'), findsOneWidget);
    final second = tester
        .getCenter(find.byKey(const ValueKey<String>('podium_avatar_b')))
        .dy;
    final third = tester
        .getCenter(find.byKey(const ValueKey<String>('podium_avatar_e')))
        .dy;
    expect(second, lessThan(third));
    await tester.tap(find.byKey(const ValueKey<String>('podium_avatar_b')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.rankTiedTitle(2)), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_b')), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_c')), findsOneWidget);
    expect(find.byKey(const ValueKey('tied_d')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('exactly two tied at rank 1, 2 and 3 open the tied sheet', (
    tester,
  ) async {
    for (final rank in <int>[1, 2, 3]) {
      final rows = <RankingBoardRow>[
        if (rank != 1) _row(id: 'r1_$rank', name: 'أول', place: 1, value: 100),
        _row(id: 'a_$rank', name: 'متساوي أ', place: rank, value: 80),
        _row(id: 'b_$rank', name: 'متساوي ب', place: rank, value: 80),
        if (rank != 1)
          _row(
            id: 'other_$rank',
            name: 'آخر',
            place: rank == 2 ? 3 : 2,
            value: rank == 2 ? 70 : 90,
          ),
      ];
      final repository = _FakeRankingRepository(
        rows: {(RankingClassification.points, RankingPeriod.allTime): rows},
        positions: {
          (
            RankingClassification.points,
            RankingPeriod.allTime,
          ): const RankingPosition(
            place: 1,
            value: 100,
            participants: 4,
            activeDays: 5,
            pages: 100,
          ),
        },
      );
      await pumpRanking(tester, repository: repository);
      final l10n = l10nOf(tester);
      await tester.tap(find.byKey(ValueKey<String>('podium_avatar_a_$rank')));
      await tester.pumpAndSettle();
      expect(
        find.text(l10n.rankTiedTitle(rank)),
        findsOneWidget,
        reason: 'rank $rank must open the tied sheet for two users',
      );
      expect(find.byKey(ValueKey<String>('tied_a_$rank')), findsOneWidget);
      expect(find.byKey(ValueKey<String>('tied_b_$rank')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }
  });

  testWidgets('tied podium hides names even at a large text scale', (
    tester,
  ) async {
    final repository = _FakeRankingRepository(
      rows: {
        (RankingClassification.points, RankingPeriod.allTime): [
          _row(id: 'a', name: 'عبد الرحمن محمد الأنصاري', place: 1, value: 100),
          _row(id: 'b', name: 'Alexandria Bartholomew', place: 1, value: 100),
          _row(id: 'c', name: 'ثالث', place: 3, value: 80),
        ],
      },
      positions: {
        (
          RankingClassification.points,
          RankingPeriod.allTime,
        ): const RankingPosition(
          place: 1,
          value: 100,
          participants: 3,
          activeDays: 5,
          pages: 100,
        ),
      },
    );
    await pumpRanking(
      tester,
      repository: repository,
      textScaler: const TextScaler.linear(1.8),
    );
    expect(find.text('عبد الرحمن محمد الأنصاري'), findsNothing);
    expect(find.text('Alexandria Bartholomew'), findsNothing);
    expect(find.text('ثالث'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
