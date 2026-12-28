import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/data/repositories/member_profile_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/ui/screens/member/member_profile_screen.dart';
import 'package:material_ui/material_ui.dart';

class _Profiles extends MemberProfileRepository {
  _Profiles(this.byScope);

  final Map<String, MemberProfileSummary> byScope;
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

void main() {
  MemberProfileSummary summary({
    bool isSelf = false,
    bool inGroup = true,
    String? role = 'member',
    String? joinedAt = '2026-03-12T00:00:00Z',
    int? personalStreak = 4,
    int points = 321,
    int pages = 410,
    int khatmahs = 3,
    int rank = 7,
    bool canReport = true,
    List<Map<String, Object?>> badges = const <Map<String, Object?>>[],
    List<Map<String, Object?>> shared = const <Map<String, Object?>>[],
    List<Map<String, Object?>> week = const <Map<String, Object?>>[],
    Map<String, Object?>? memberGroup,
  }) => MemberProfileSummary.fromJson(<String, Object?>{
    'user_id': 'u1',
    'display_name': 'هو',
    'avatar_url': null,
    'is_self': isSelf,
    'group_id': inGroup ? 'g1' : null,
    'in_group': inGroup,
    'role': inGroup ? role : null,
    'joined_at': joinedAt,
    'personal_streak': personalStreak,
    'group_streak': 5,
    'points_total': points,
    'pages_total': pages,
    'khatmahs_done': khatmahs,
    'rank': rank,
    'badges': badges,
    'week': week,
    'capabilities': <String, Object?>{
      'is_self': isSelf,
      'can_nudge': inGroup && !isSelf,
      'can_report': canReport,
      'can_view_penalties': false,
    },
    'penalties': const <Map<String, Object?>>[],
    'shared_groups': shared,
    'member_group': memberGroup,
    'server_now': '2026-12-25T10:00:00Z',
  });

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

  Widget scoped(Widget child, MemberProfileRepository repository) {
    final container = ProviderContainer(
      overrides: [
        memberProfileRepositoryProvider.overrideWithValue(repository),
      ],
    );
    addTearDown(container.dispose);
    return UncontrolledProviderScope(container: container, child: app(child));
  }

  testWidgets('V2 profile shows real facts, earned badges only, no nudge', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      scoped(
        MemberProfileScreen(
          userId: 'u1',
          groupId: 'g1',
          onEncourage: (_) async => true,
          onReport: (_) async {},
          extras: const MemberProfileExtras(place: 7),
        ),
        _Profiles({
          'g1': summary(
            badges: const <Map<String, Object?>>[
              {'badge_id': 'champion_week', 'count': 3, 'current': false},
              {'badge_id': 'first_khatmah', 'count': 1, 'current': false},
            ],
            week: const <Map<String, Object?>>[
              {'day': '2026-12-19', 'status': 'completed'},
              {'day': '2026-12-20', 'status': 'missed'},
              {'day': '2026-12-21', 'status': 'none'},
              {'day': '2026-12-22', 'status': 'none'},
              {'day': '2026-12-23', 'status': 'none'},
              {'day': '2026-12-24', 'status': 'none'},
              {'day': '2026-12-25', 'status': 'pending'},
            ],
          ),
        }),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.profileTitle), findsOneWidget);
    expect(find.text('7'), findsWidgets);
    expect(find.text(l10n.streakCountShort(4)), findsOneWidget);
    expect(find.text('12 / 3 / 2026'), findsOneWidget);
    expect(find.text(l10n.profileBadgesLabel), findsOneWidget);
    expect(find.text('بطل الأسبوع'), findsOneWidget);
    expect(find.text('×3'), findsOneWidget);
    expect(find.text('الختمة الأولى'), findsOneWidget);
    // A regular member's profile has no app-admin Group row.
    expect(find.text(l10n.profileGroupLabel), findsNothing);
    // Locked badges and progress never appear in the profile.
    expect(find.text('ثبات 30'), findsNothing);
    expect(find.text(l10n.encourage), findsNothing);
    expect(find.text(l10n.reportMemberAction), findsOneWidget);
    expect(find.text(l10n.profileSanctionsLabel), findsNothing);
    // Week labels are Saturday..Friday.
    expect(find.text(l10n.saturday), findsOneWidget);
    expect(find.text(l10n.friday), findsOneWidget);
  });

  testWidgets('the app-admin profile shows the member current group', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      scoped(
        MemberProfileScreen(userId: 'u1', onReset: () {}),
        _Profiles({
          '': summary(
            inGroup: false,
            canReport: false,
            memberGroup: const <String, Object?>{
              'id': 'g2',
              'name': 'رفقة الصباح',
              'member_count': 5,
              'cover': 1,
              'icon_name': 'users',
              'picture_url': null,
            },
          ),
        }),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.profileGroupLabel), findsOneWidget);
    expect(find.text('رفقة الصباح'), findsOneWidget);
  });

  testWidgets('a shared group re-scopes in place with name-only rows', (
    tester,
  ) async {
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
      scoped(const MemberProfileScreen(userId: 'u1', groupId: 'g1'), profiles),
    );
    await tester.pumpAndSettle();
    expect(profiles.reads, <String?>['g1']);

    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.sharedGroupsHint), findsNothing);
    expect(find.text('مجموعة ثانية'), findsOneWidget);
    expect(find.text(l10n.membersCount(4)), findsNothing);

    await tester.ensureVisible(find.text('مجموعة ثانية'));
    await tester.pump();
    await tester.tap(find.text('مجموعة ثانية'));
    await tester.pumpAndSettle();
    expect(profiles.reads, <String?>['g1', 'g2']);
    expect(find.byType(MemberProfileScreen), findsOneWidget);
  });

  testWidgets('general board profile has no role row and no sanctions', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      scoped(
        MemberProfileScreen(userId: 'u1', onReportAnywhere: () {}),
        _Profiles({'': summary(inGroup: false, canReport: false)}),
      ),
    );
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(
      tester.element(find.byType(MemberProfileScreen)),
    );
    expect(find.text(l10n.profileRoleLabel), findsNothing);
    expect(find.text('—'), findsNothing);
    expect(find.text(l10n.streakCountShort(4)), findsOneWidget);
    expect(find.text('12 / 3 / 2026'), findsOneWidget);
    expect(find.text(l10n.reportMemberAction), findsOneWidget);
    expect(find.text(l10n.profileSanctionsLabel), findsNothing);
  });

  testWidgets('the administrator actions appear only when offered', (
    tester,
  ) async {
    phone(tester);
    var resets = 0;
    Widget screen({required bool withActions}) => scoped(
      MemberProfileScreen(
        userId: 'u1',
        groupId: 'g1',
        onReset: withActions ? () => resets++ : null,
      ),
      _Profiles({'g1': summary()}),
    );

    await tester.pumpWidget(screen(withActions: true));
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

    await tester.pumpWidget(screen(withActions: false));
    await tester.pumpAndSettle();
    expect(find.text(l10n.memberAdminActions), findsNothing);
  });

  testWidgets('the screen lays out at a 1.3× font without overflowing', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      scoped(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
          child: MemberProfileScreen(
            userId: 'u1',
            groupId: 'g1',
            onReport: (_) async {},
            onReset: () {},
            extras: const MemberProfileExtras(place: 12, boardPoints: 40),
          ),
        ),
        _Profiles({
          'g1': summary(
            badges: const <Map<String, Object?>>[
              {'badge_id': 'first_khatmah', 'count': 1, 'current': false},
              {'badge_id': 'five_khatmahs', 'count': 1, 'current': false},
              {'badge_id': 'thousand_pages', 'count': 1, 'current': false},
            ],
            week: const <Map<String, Object?>>[
              {'day': '2026-12-19', 'status': 'completed'},
              {'day': '2026-12-20', 'status': 'missed'},
              {'day': '2026-12-21', 'status': 'none'},
              {'day': '2026-12-22', 'status': 'none'},
              {'day': '2026-12-23', 'status': 'none'},
              {'day': '2026-12-24', 'status': 'none'},
              {'day': '2026-12-25', 'status': 'pending'},
            ],
            shared: const <Map<String, Object?>>[
              {
                'id': 'g2',
                'name': 'مجموعة ثانية طويلة الاسم',
                'member_count': 4,
              },
            ],
          ),
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
