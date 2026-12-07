import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:mocktail/mocktail.dart';

class _MockGroupRepository extends Mock implements GroupRepository;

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

  late _MockGroupRepository repository;

  setUp(() => repository = _MockGroupRepository());

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [groupRepositoryProvider.overrideWithValue(repository)],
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
          isAdmin: true,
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
