import 'package:cupertino_ui/cupertino_ui.dart'
    show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart'
    show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_today_counts.dart';
import 'package:khatwa/data/models/pending_join_request.dart';
import 'package:khatwa/data/models/public_group.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/ui/models/ui_mappers.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/screens/about/about_screen.dart';
import 'package:khatwa/ui/screens/groups/groups_screen.dart';
import 'package:khatwa/ui/widgets/design/verification_badge.dart';
import 'package:khatwa/ui/widgets/group_membership_dialogs.dart';
import 'package:khatwa/ui/widgets/khatwa_search_field.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeGroupRepository extends GroupRepository {
  _FakeGroupRepository({
    required this.mine,
    required this.public,
    required this.counts,
  });

  final List<Group> mine;
  final List<PublicGroup> public;
  final List<GroupTodayCounts> counts;

  @override
  Future<List<Group>> fetchMyGroups() async => mine;

  @override
  Future<List<PublicGroup>> fetchPublicGroups({int limit = 30}) async => public;

  @override
  Future<List<GroupTodayCounts>> fetchGroupsToday() async => counts;

  @override
  Future<List<PendingJoinRequest>> fetchMyJoinRequests() async =>
      const <PendingJoinRequest>[];
}

Group _group(String id, String name) => Group(
  id: id,
  name: name,
  type: GroupType.public,
  inviteCode: 'ABCD',
  pagesPerDay: 5,
  currentGroupPage: 20,
  adminId: 'u1',
  status: GroupStatus.active,
  memberCount: 4,
);

PublicGroup _public(String id, String name) => PublicGroup(
  id: id,
  name: name,
  pagesPerDay: 5,
  memberCount: 3,
  isMember: false,
  isFull: false,
);

Widget _app(Widget home, {bool dark = false, double textScale = 1}) =>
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
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: child!,
          ),
        ),
        home: home,
      ),
    );

ProviderContainer _container(_FakeGroupRepository repository) {
  final container = ProviderContainer(
    overrides: [groupRepositoryProvider.overrideWithValue(repository)],
  );
  addTearDown(container.dispose);
  return container;
}

Widget _groupsApp(ProviderContainer container, ScrollController controller) {
  return UncontrolledProviderScope(
    container: container,
    child: _app(Scaffold(body: GroupsScreen(scrollController: controller))),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    // Keeps the shared-preferences provider warm if a screen asks for it.
    expect(prefs, isNotNull);
  });

  testWidgets('joining another group asks a concise confirmation', (
    tester,
  ) async {
    bool? answer;
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () async {
                  answer = await showLeaveCurrentGroupConfirm(
                    context,
                    title: AppLocalizations.of(context)
                        .joinConfirmTitle(isolateName('رفقة الختمة')),
                    currentGroupName: 'رفقة الصباح',
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    expect(
      find.text(l10n.joinConfirmTitle(isolateName('رفقة الختمة'))),
      findsOneWidget,
    );
    expect(
      find.text(l10n.leaveCurrentGroupLine(isolateName('رفقة الصباح'))),
      findsOneWidget,
    );
    expect(find.text(l10n.progressStaysLine), findsOneWidget);
    expect(find.text(l10n.confirm), findsOneWidget);
    expect(find.text(l10n.cancel), findsOneWidget);
    await tester.tap(find.text(l10n.cancel));
    await tester.pumpAndSettle();
    expect(answer, isFalse);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('leaveConfirmOk')));
    await tester.pumpAndSettle();
    expect(answer, isTrue);
  });

  testWidgets('the ahead refusal is a distinct one-button popup', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showAheadBlockedDialog(
                  context,
                  userPage: 25,
                  groupPage: 10,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    expect(find.text(l10n.cannotJoinTitle), findsOneWidget);
    expect(find.text(l10n.aheadOfGroupReason(25, 10)), findsOneWidget);
    expect(find.text(l10n.okLabel), findsOneWidget);
    expect(find.text(l10n.join), findsNothing);
    expect(find.text(l10n.confirm), findsNothing);
    expect(find.byIcon(LucideIcons.shieldAlert), findsOneWidget);
  });

  testWidgets('both modals and the groups screen survive dark + large font', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeGroupRepository(
      mine: <Group>[_group('g1', 'رفقة الختمة')],
      public: <PublicGroup>[_public('g2', 'رفقة الصباح')],
      counts: const <GroupTodayCounts>[
        GroupTodayCounts(groupId: 'g1', memberCount: 4, doneCount: 2),
      ],
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: _container(repository),
        child: _app(
          Scaffold(body: GroupsScreen(scrollController: controller)),
          dark: true,
          textScale: 1.5,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(
      _app(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => showLeaveCurrentGroupConfirm(
                  context,
                  title: 'الانضمام إلى «مجموعة»',
                  currentGroupName: 'مجموعتي',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        dark: true,
        textScale: 1.5,
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('leaveConfirmCancel')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('leaveConfirmOk')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('groups screen puts my group first and actions at the end', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1200)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeGroupRepository(
      mine: <Group>[_group('g1', 'رفقة الختمة')],
      public: <PublicGroup>[
        _public('g2', 'رفقة الصباح'),
        _public('g3', 'رفقة المساء'),
      ],
      counts: const <GroupTodayCounts>[
        GroupTodayCounts(groupId: 'g1', memberCount: 4, doneCount: 2),
      ],
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_groupsApp(_container(repository), controller));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    final myHeading = find.text(l10n.myGroupSection);
    final joinHeading = find.text(l10n.groupsCanJoinSection);
    final myCard = find.byKey(const ValueKey<String>('myGroupCard'));
    final createAction = find.byKey(
      const ValueKey<String>('createPrivateGroupAction'),
    );
    final codeAction = find.byKey(const ValueKey<String>('joinWithCodeAction'));
    final search = find.text(l10n.searchPublicGroupsHint);
    final plusIcon = find.byKey(const ValueKey<String>('createGroup'));
    final codeIcon = find.byKey(const ValueKey<String>('joinByCode'));
    expect(myHeading, findsOneWidget);
    expect(joinHeading, findsOneWidget);
    expect(myCard, findsOneWidget);
    expect(plusIcon, findsOneWidget);
    expect(codeIcon, findsOneWidget);
    expect(search, findsOneWidget);
    expect(find.text('رفقة الختمة'), findsOneWidget);
    expect(find.text('رفقة الصباح'), findsOneWidget);
    expect(createAction, findsOneWidget);
    expect(codeAction, findsOneWidget);
    expect(find.text(l10n.createPrivateGroup), findsOneWidget);
    expect(find.text(l10n.joinWithCode), findsOneWidget);
    expect(find.text(l10n.groupActionsHint), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('groupActionsIcon')),
      findsOneWidget,
    );
    expect(find.text('3% ${l10n.khatmahOf}'), findsOneWidget);
    // Header icons + search are above the my-group section; my group is
    // below search and above the joinable list; the green actions card is
    // last with its two buttons side by side.
    expect(
      tester.getTopLeft(search).dy,
      lessThan(tester.getTopLeft(myHeading).dy),
    );
    final searchField = find.byType(KhatwaSearchField);
    expect(
      tester.getTopLeft(myHeading).dy - tester.getBottomLeft(searchField).dy,
      lessThan(16),
    );
    expect(
      tester.getTopLeft(plusIcon).dy,
      lessThan(tester.getTopLeft(search).dy),
    );
    expect(
      tester.getTopLeft(myHeading).dy,
      lessThan(tester.getTopLeft(joinHeading).dy),
    );
    expect(
      tester.getTopLeft(myCard).dy,
      lessThan(tester.getTopLeft(joinHeading).dy),
    );
    expect(
      tester.getTopLeft(myCard).dy,
      lessThan(tester.getTopLeft(createAction).dy),
    );
    expect(
      tester.getTopLeft(find.text('رفقة المساء')).dy,
      lessThan(tester.getTopLeft(createAction).dy),
    );
    expect(
      (tester.getCenter(createAction).dy - tester.getCenter(codeAction).dy)
          .abs(),
      lessThan(1.0),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('no group hides the my-group section entirely', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 1000)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = _FakeGroupRepository(
      mine: const <Group>[],
      public: <PublicGroup>[_public('g2', 'رفقة الصباح')],
      counts: const <GroupTodayCounts>[],
    );
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_groupsApp(_container(repository), controller));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    expect(find.text(l10n.myGroupSection), findsNothing);
    expect(find.byKey(const ValueKey<String>('myGroupCard')), findsNothing);
    expect(find.text(l10n.groupsCanJoinSection), findsOneWidget);
    expect(find.text(l10n.groupActionsHint), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('groupActionsIcon')),
      findsOneWidget,
    );
    final searchField = find.byType(KhatwaSearchField);
    final joinHeading = find.text(l10n.groupsCanJoinSection);
    expect(
      tester.getTopLeft(joinHeading).dy - tester.getBottomLeft(searchField).dy,
      lessThan(16),
    );
    expect(
      find.byKey(const ValueKey<String>('createPrivateGroupAction')),
      findsOneWidget,
    );
  });

  testWidgets('about offers the six cards including adhkar and prayer', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 1400)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(const AboutScreen()));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    expect(find.text(l10n.aboutFeatureDailyTitle), findsOneWidget);
    expect(find.text(l10n.aboutFeatureFriendsTitle), findsOneWidget);
    expect(find.text(l10n.aboutFeatureStreakTitle), findsOneWidget);
    expect(find.text(l10n.aboutFeaturePointsTitle), findsOneWidget);
    expect(find.text(l10n.aboutFeatureAdhkarTitle), findsOneWidget);
    expect(find.text(l10n.aboutFeaturePrayerTitle), findsOneWidget);
  });

  testWidgets('a backlog shows from the reached page with remaining count', (
    tester,
  ) async {
    final group = _group('g1', 'رفقة');
    final assignment = DailyAssignment(
      id: 'a1',
      groupId: 'g1',
      userId: 'u1',
      assignmentDate: DateTime(2026, 12, 28),
      startPage: 20,
      endPage: 84,
      status: AssignmentStatus.pending,
      dueStartPage: 81,
      dueEndPage: 84,
    );
    TodayWirdView viewFor(DailyAssignment a) => uiTodayWird(
      group: group,
      wird: WirdView(assignment: a),
      members: const [],
      week: const [],
      surahNames: List<String>.filled(605, 'البقرة'),
      currentUserId: 'u1',
    );

    final initial = viewFor(assignment);
    // No live reading yet: starts at start_page 20, never 19.
    expect(initial.fromPage, 20);
    expect(initial.toPage, 84);
    expect(initial.pageCount, 65);
    expect(initial.hasLeadingReadPage, isFalse);

    final reached = viewFor(assignment.copyWith(currentPage: 34));
    expect(reached.fromPage, 34);
    expect(reached.toPage, 84);
    expect(reached.pageCount, 50);
    expect(reached.hasLeadingReadPage, isTrue);

    final back = viewFor(assignment.copyWith(currentPage: 30));
    expect(back.fromPage, 30);
    expect(back.pageCount, 54);

    expect(initial.surahName, 'البقرة');
  });

  testWidgets('verification badge sheet puts the badge above its title', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Scaffold(
          body: Center(
            child: VerificationBadgeButton(
              tier: VerificationBadgeTier.gold,
              size: 28,
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(VerificationBadgeGlyph));
    await tester.pumpAndSettle();
    final l10n = AppLocalizations.of(tester.element(find.byType(Scaffold)));
    final glyph = find.byType(VerificationBadgeGlyph).last;
    final title = find.text(l10n.verifiedOwnerTitle);
    final detail = find.text(l10n.verifiedGoldDetail);
    expect(title, findsOneWidget);
    expect(detail, findsOneWidget);
    expect(tester.getTopLeft(glyph).dy, lessThan(tester.getTopLeft(title).dy));
    expect(tester.getTopLeft(title).dy, lessThan(tester.getTopLeft(detail).dy));
    expect(find.byIcon(LucideIcons.x), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
