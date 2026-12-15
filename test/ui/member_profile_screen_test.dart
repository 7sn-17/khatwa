import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/time/clock_label.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/data/repositories/member_profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:material_ui/material_ui.dart';

/// The one read, answered from a table instead of the network.
///
/// The screen is a `@riverpod` family keyed on (user, group), so a test cannot
/// override the family itself without the scoped-provider rule biting; it
/// overrides the **repository** instead, which is also closer to what the
/// screen really does — one read, whose answer depends on the scope. [reads]
/// records the order the screen asked in, which is how the re-scope is proved.
class _Profiles extends MemberProfileRepository {
  _Profiles(this.byScope);

  /// Keyed as `'groupId'` (the happy path) and `'groupId@userId'`.
  final Map<String, MemberProfileSummary> byScope;

  /// Every group id the screen asked for, in order. Null → the app-wide read.
  final List<String?> reads = <String?>[];

  @override
  Future<MemberProfileSummary> fetch({
    required String userId,
    String? groupId,
  }) async {
    reads.add(groupId);
    final row = byScope['$groupId@$userId'] ?? byScope[groupId ?? ''];
    if (row == null) throw StateError('no fixture for $groupId');
    return row;
  }
}

/// The member profile, as a screen.
///
/// It is the one profile every surface opens, so what is asserted here is the
/// contract those surfaces rely on: the day the caller hands over, the state
/// the encourage control wears, the shared groups that re-scope the screen
/// **in place** (the route stack must not grow), the administrator's two
/// decisions when and only when the surface offers them, and a layout that
/// survives a 1.3× system font.
void main() {
  MemberProfileSummary summary({
    bool isSelf = false,
    bool canNudge = false,
    bool canReport = false,
    List<Map<String, Object?>> shared = const <Map<String, Object?>>[],
  }) => MemberProfileSummary.fromJson(<String, Object?>{
    'user_id': 'u1',
    'display_name': 'هو',
    'avatar_url': null,
    'is_self': isSelf,
    'group_id': 'g1',
    'in_group': true,
    'role': 'member',
    'joined_at': null,
    'personal_streak': 3,
    'group_streak': 5,
    'points_total': 12,
    'pages_total': 30,
    'khatmahs_done': 0,
    'week': const <Map<String, Object?>>[],
    'capabilities': <String, Object?>{
      'is_self': isSelf,
      'can_nudge': canNudge,
      'can_report': canReport,
    },
    'shared_groups': shared,
  });

  /// A real phone's surface: the harness default of 800×600 scales every `.sp`
  /// differently from the device, so nothing here would be the size a member
  /// sees.
  void phone(WidgetTester tester) {
    tester.view
      ..physicalSize = const Size(392.73, 800.73)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Widget app(Widget child) => ScreenUtilInit(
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
      home: child,
    ),
  );

  testWidgets('the roster hands over today, and the screen shows it', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileRepositoryProvider.overrideWithValue(
            _Profiles({'g1': summary(canNudge: true, canReport: true)}),
          ),
        ],
        child: app(
          MemberProfileScreen(
            userId: 'u1',
            groupId: 'g1',
            // The controls draw only when the caller offers them, exactly as
            // the roster does.
            onEncourage: (_) async => true,
            onReport: (_) async {},
            extras: const MemberProfileExtras(
              wirdDone: true,
              bidPages: 7,
              bidFinished: true,
              pagesToday: 4,
              finishedAt: '17:45',
              // The caller's own nudge is spent, so the control is the
              // server's «شجّعته اليوم» and not a second invitation.
              encourage: EncourageOffer.settled,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.today), findsOneWidget);
    expect(find.text(l10n.wirdDoneStatus), findsOneWidget);
    expect(find.text(l10n.bidDoneToday(7)), findsOneWidget);
    expect(find.text(l10n.pagesTodayLabel), findsOneWidget);
    // 17:45 is the shape that is stored; the member reads a 12-hour clock.
    expect(find.text(finishedAtText('17:45', l10n)), findsOneWidget);
    expect(find.text(l10n.encouragedTodayLabel), findsOneWidget);
    expect(find.text(l10n.report), findsOneWidget);
    // A screen has a title and a way back, not a grab handle.
    expect(find.text(l10n.profileTitle), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
  });

  testWidgets('an off control says why, and the board place is shown', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileRepositoryProvider.overrideWithValue(
            _Profiles({'g1': summary(canNudge: true)}),
          ),
        ],
        child: app(
          MemberProfileScreen(
            userId: 'u1',
            groupId: 'g1',
            onEncourage: (_) async => true,
            extras: const MemberProfileExtras(
              place: 7,
              boardPoints: 120,
              encourage: EncourageOffer.off,
              encourageOffDetail: 'أوقف المشرف التشجيع في «مجموعة ثانية»',
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.ranking), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    // The board's own points travel with the row: on the periodic board they
    // are the period's, not the all-time total above them.
    expect(find.text(l10n.boardPointsLabel), findsOneWidget);
    expect(find.text('120'), findsOneWidget);

    // The control stays — visibly off — and tapping it explains why, rather
    // than disappearing and leaving the member to wonder.
    await tester.ensureVisible(find.text(l10n.encourageOffInGroup));
    await tester.pump();
    await tester.tap(find.text(l10n.encourageOffInGroup));
    // Two bounded pumps: the toast's own entrance, without `pumpAndSettle`
    // running the clock far enough to hide it again.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('أوقف المشرف التشجيع في «مجموعة ثانية»'), findsOneWidget);
  });

  testWidgets('a shared group re-scopes the screen in place', (tester) async {
    phone(tester);
    final profiles = _Profiles({
      'g1': summary(
        shared: const <Map<String, Object?>>[
          {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
        ],
      ),
      'g2': summary(),
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileRepositoryProvider.overrideWithValue(profiles),
        ],
        child: app(const MemberProfileScreen(userId: 'u1', groupId: 'g1')),
      ),
    );
    await tester.pumpAndSettle();
    expect(profiles.reads, <String?>['g1']);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    // The list says what it does, and each group is a row with its face.
    expect(find.text(l10n.sharedGroupsHint), findsOneWidget);
    expect(find.text('مجموعة ثانية'), findsOneWidget);
    expect(find.text(l10n.membersCount(4)), findsOneWidget);

    await tester.ensureVisible(find.text('مجموعة ثانية'));
    await tester.pump();
    await tester.tap(find.text('مجموعة ثانية'));
    await tester.pumpAndSettle();

    // The same screen, re-read for that group: nothing was pushed.
    expect(profiles.reads, <String?>['g1', 'g2']);
    expect(find.byType(MemberProfileScreen), findsOneWidget);
  });

  testWidgets('the administrator actions appear only when offered', (
    tester,
  ) async {
    phone(tester);
    var resets = 0;
    Widget build({required bool withActions}) => ProviderScope(
      overrides: [
        memberProfileRepositoryProvider.overrideWithValue(
          _Profiles({'g1': summary()}),
        ),
      ],
      child: app(
        MemberProfileScreen(
          userId: 'u1',
          groupId: 'g1',
          onReset: withActions ? () => resets++ : null,
        ),
      ),
    );

    await tester.pumpWidget(build(withActions: true));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.memberAdminActions), findsOneWidget);
    await tester.ensureVisible(find.text(l10n.memberResetPointsAndPages));
    await tester.pump();
    await tester.tap(find.text(l10n.memberResetPointsAndPages));
    await tester.pump();
    expect(resets, 1);

    // A member-facing surface passes neither, and nothing about management is
    // drawn at all.
    await tester.pumpWidget(build(withActions: false));
    await tester.pumpAndSettle();
    expect(find.text(l10n.memberAdminActions), findsNothing);
    expect(find.text(l10n.memberResetPointsAndPages), findsNothing);
  });

  testWidgets('the screen lays out at a 1.3× font without overflowing', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          memberProfileRepositoryProvider.overrideWithValue(
            _Profiles({
              'g1': summary(
                canNudge: true,
                canReport: true,
                shared: const <Map<String, Object?>>[
                  {'id': 'g2', 'name': 'مجموعة ثانية', 'member_count': 4},
                ],
              ),
            }),
          ),
        ],
        child: app(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
            child: MemberProfileScreen(
              userId: 'u1',
              groupId: 'g1',
              onEncourage: (_) async => true,
              onReport: (_) async {},
              onReset: () {},
              extras: const MemberProfileExtras(
                wirdDone: false,
                pagesToday: 0,
                place: 12,
                boardPoints: 40,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // A yellow striped overflow is an exception, not a visual detail.
    expect(tester.takeException(), isNull);
  });
}
