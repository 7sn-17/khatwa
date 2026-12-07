import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/data/models/group.dart';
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
}
