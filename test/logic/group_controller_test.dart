import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/models/group_assignment_change.dart';
import 'package:khatwa/core/models/group_role.dart';
import 'package:khatwa/core/models/push_message.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/repositories/group_realtime_repository.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/logic/services/push_service.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockGroupRepository extends Mock implements GroupRepository;

class _MockRealtimeRepository extends Mock implements GroupRealtimeRepository;

class _MockPushService extends Mock implements PushService;

void main() {
  const group = Group(
    id: 'g1',
    name: 'G1',
    type: GroupType.private,
    inviteCode: '123456',
    pagesPerDay: 2,
    currentGroupPage: 0,
    adminId: 'u1',
    status: GroupStatus.active,
  );

  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockGroupRepository repository;
  late _MockRealtimeRepository realtime;
  late _MockPushService push;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    repository = _MockGroupRepository();
    realtime = _MockRealtimeRepository();
    push = _MockPushService();
    // The day view listens to Realtime and to foreground pushes; keep both
    // quiet so no Firebase or socket is touched in a unit test.
    when(() => realtime.watch(any()))
        .thenAnswer((_) => const Stream<GroupAssignmentChange>.empty());
    when(() => push.foregroundMessages)
        .thenAnswer((_) => const Stream<PushMessage>.empty());
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        groupRepositoryProvider.overrideWithValue(repository),
        groupRealtimeRepositoryProvider.overrideWithValue(realtime),
        pushServiceProvider.overrideWithValue(push),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('create calls the repository and returns the new group', () async {
    when(() => repository.fetchMyGroups())
        .thenAnswer((_) async => const <Group>[]);
    when(() => repository.createGroup(name: 'G1', pagesPerDay: 2))
        .thenAnswer((_) async => group);

    final container = makeContainer();
    await container.read(myGroupsProvider.future);
    final created = await container
        .read(myGroupsProvider.notifier)
        .create(name: 'G1', pagesPerDay: 2);

    expect(created.id, 'g1');
    verify(() => repository.createGroup(name: 'G1', pagesPerDay: 2)).called(1);
  });

  test('join surfaces the mapped GroupException', () async {
    when(() => repository.fetchMyGroups())
        .thenAnswer((_) async => const <Group>[]);
    when(() => repository.joinByCode('000000'))
        .thenThrow(const GroupException(GroupError.invalidCode));

    final container = makeContainer();
    await container.read(myGroupsProvider.future);

    await expectLater(
      container.read(myGroupsProvider.notifier).join('000000'),
      throwsA(
        isA<GroupException>().having(
          (error) => error.error,
          'error',
          GroupError.invalidCode,
        ),
      ),
    );
  });

  test('leave and end delegate to the repository', () async {
    when(() => repository.fetchMyGroups())
        .thenAnswer((_) async => const <Group>[]);
    when(() => repository.leaveGroup('g1', successor: any(named: 'successor')))
        .thenAnswer((_) async {});
    when(() => repository.endGroup('g1')).thenAnswer((_) async {});

    final container = makeContainer();
    await container.read(myGroupsProvider.future);
    await container.read(myGroupsProvider.notifier).leave('g1');
    await container.read(myGroupsProvider.notifier).end('g1');

    verify(
      () => repository.leaveGroup('g1', successor: any(named: 'successor')),
    ).called(1);
    verify(() => repository.endGroup('g1')).called(1);
  });

  test('groupDay exposes the day view rows', () async {
    when(() => repository.fetchDayView('g1')).thenAnswer(
      (_) async => const [
        GroupMemberDay(
          userId: 'u1',
          displayName: 'U1',
          role: GroupRole.admin,
          personalStreak: 4,
          groupStreak: 3,
          status: DayStatus.finished,
        ),
      ],
    );

    final container = makeContainer();
    final days = await container.read(groupDayProvider('g1').future);

    expect(days.single.displayName, 'U1');
    expect(days.single.isAdmin, isTrue);
    expect(days.single.status, DayStatus.finished);
    expect(days.single.groupStreak, 3);
  });

  test('groupDay falls back to the cache when the fetch fails', () async {
    when(() => repository.fetchDayView('g1')).thenThrow(Exception('offline'));

    final container = makeContainer();
    // Warm the cache with a previous successful load.
    await container.read(groupDayStoreProvider).writeDayView('g1', const [
      GroupMemberDay(
        userId: 'u1',
        displayName: 'U1',
        role: GroupRole.member,
        personalStreak: 1,
        groupStreak: 2,
        status: DayStatus.pending,
      ),
    ]);

    final days = await container.read(groupDayProvider('g1').future);
    expect(days.single.displayName, 'U1');
    expect(days.single.status, DayStatus.pending);
  });

  test('myGroups paints the cached groups when the network fails', () async {
    final c = makeContainer();
    await c.read(groupDayStoreProvider).writeMyGroups(const <Group>[group]);
    when(() => repository.fetchMyGroups()).thenThrow(Exception('offline'));
    final groups = await c.read(myGroupsProvider.future);
    expect(groups.single.id, 'g1');
  });

  test('GroupMemberDay maps a raw row, including a missing assignment', () {
    final day = GroupMemberDay.fromJson(<String, Object?>{
      'user_id': 'u2',
      'display_name': 'U2',
      'avatar_url': null,
      'role': 'member',
      'personal_streak': 0,
      'group_streak': 2,
      'has_assignment': false,
      'status': null,
      'start_page': null,
      'end_page': null,
      'group_froze_on': '2026-12-04',
    });

    expect(day.isAdmin, isFalse);
    expect(day.status, DayStatus.none);
    expect(day.groupFrozeOn, DateTime(2026, 12, 4));
    expect(day.groupStreak, 2);
  });
}
