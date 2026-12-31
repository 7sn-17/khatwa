import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/repositories/wird_repository.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';
import 'package:khatwa/logic/services/pending_completions_store.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockWirdRepository extends Mock implements WirdRepository;

DailyAssignment _assignmentWith({
  AssignmentStatus status = AssignmentStatus.pending,
}) => DailyAssignment(
  id: 'a1',
  groupId: 'g1',
  userId: 'u1',
  assignmentDate: DateTime(2026, 12, 7),
  startPage: 1,
  endPage: 2,
  status: status,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockWirdRepository repository;
  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    repository = _MockWirdRepository();
  });

  ProviderContainer makeContainer() {
    final container = ProviderContainer(
      overrides: [
        wirdRepositoryProvider.overrideWithValue(repository),
        sharedPreferencesProvider.overrideWithValue(preferences),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  void stubComplete({required DailyAssignment result}) {
    when(
      () => repository.complete(
        assignmentId: any(named: 'assignmentId'),
        idempotencyKey: any(named: 'idempotencyKey'),
        clientTime: any(named: 'clientTime'),
      ),
    ).thenAnswer((_) async => result);
  }

  test("loads and exposes today's assignment", () async {
    when(() => repository.fetchToday('g1'))
        .thenAnswer((_) async => _assignmentWith());

    final container = makeContainer();
    final view = await container.read(todayWirdProvider('g1').future);

    expect(view.assignment?.id, 'a1');
    expect(view.isCompleted, isFalse);
  });

  test('complete stores the server result and clears any queue', () async {
    when(() => repository.fetchToday('g1'))
        .thenAnswer((_) async => _assignmentWith());
    stubComplete(result: _assignmentWith(status: AssignmentStatus.completed));

    final container = makeContainer();
    await container.read(todayWirdProvider('g1').future);
    await container.read(todayWirdProvider('g1').notifier).complete();

    final view = container.read(todayWirdProvider('g1')).value;
    expect(view?.isCompleted, isTrue);
    expect(view?.pendingSync, isFalse);
    expect(PendingWirdStore(preferences).load(), isEmpty);
  });

  test('an offline finish is queued and shown as pending', () async {
    when(() => repository.fetchToday('g1'))
        .thenAnswer((_) async => _assignmentWith());
    when(
      () => repository.complete(
        assignmentId: any(named: 'assignmentId'),
        idempotencyKey: any(named: 'idempotencyKey'),
        clientTime: any(named: 'clientTime'),
      ),
    ).thenThrow(Exception('offline'));

    final container = makeContainer();
    await container.read(todayWirdProvider('g1').future);
    await container.read(todayWirdProvider('g1').notifier).complete();

    final view = container.read(todayWirdProvider('g1')).value;
    expect(view?.isCompleted, isTrue);
    expect(view?.pendingSync, isTrue);
    expect(PendingWirdStore(preferences).load(), hasLength(1));
  });

  test('a queued finish is pushed on the next load', () async {
    await PendingWirdStore(preferences).add(
      PendingCompletion(
        assignmentId: 'a1',
        groupId: 'g1',
        idempotencyKey: 'key-queued-1',
        clientTime: DateTime(2026, 12, 7, 23, 50),
        startPage: 1,
        endPage: 2,
      ),
    );
    stubComplete(result: _assignmentWith(status: AssignmentStatus.completed));
    when(() => repository.fetchToday('g1')).thenAnswer(
      (_) async => _assignmentWith(status: AssignmentStatus.completed),
    );

    final container = makeContainer();
    final view = await container.read(todayWirdProvider('g1').future);

    expect(view.isCompleted, isTrue);
    expect(view.pendingSync, isFalse);
    expect(PendingWirdStore(preferences).load(), isEmpty);
  });

  test('a saved finish is shown when the device is offline', () async {
    await PendingWirdStore(preferences).add(
      PendingCompletion(
        assignmentId: 'a1',
        groupId: 'g1',
        idempotencyKey: 'key-queued-1',
        clientTime: DateTime(2026, 12, 7, 23, 50),
        startPage: 1,
        endPage: 2,
      ),
    );
    when(
      () => repository.complete(
        assignmentId: any(named: 'assignmentId'),
        idempotencyKey: any(named: 'idempotencyKey'),
        clientTime: any(named: 'clientTime'),
      ),
    ).thenThrow(Exception('offline'));
    when(() => repository.fetchToday('g1')).thenThrow(Exception('offline'));

    final container = makeContainer();
    final view = await container.read(todayWirdProvider('g1').future);

    expect(view.isCompleted, isTrue);
    expect(view.pendingSync, isTrue);
    expect(view.startPage, 1);
    expect(view.endPage, 2);
    expect(PendingWirdStore(preferences).load(), hasLength(1));
  });

  test('a server rejection is surfaced and never queued', () async {
    when(() => repository.fetchToday('g1'))
        .thenAnswer((_) async => _assignmentWith());
    when(
      () => repository.complete(
        assignmentId: any(named: 'assignmentId'),
        idempotencyKey: any(named: 'idempotencyKey'),
        clientTime: any(named: 'clientTime'),
      ),
    ).thenThrow(const WirdException(WirdError.wrongDay));

    final container = makeContainer();
    await container.read(todayWirdProvider('g1').future);

    await expectLater(
      container.read(todayWirdProvider('g1').notifier).complete(),
      throwsA(
        isA<WirdException>().having(
          (error) => error.error,
          'error',
          WirdError.wrongDay,
        ),
      ),
    );
    expect(PendingWirdStore(preferences).load(), isEmpty);
  });

  test('undo clears the finish', () async {
    when(() => repository.fetchToday('g1')).thenAnswer(
      (_) async => _assignmentWith(status: AssignmentStatus.completed),
    );
    when(() => repository.undo('a1', clientTime: any(named: 'clientTime')))
        .thenAnswer((_) async => _assignmentWith());

    final container = makeContainer();
    await container.read(todayWirdProvider('g1').future);
    await container.read(todayWirdProvider('g1').notifier).undo();

    expect(container.read(todayWirdProvider('g1')).value?.isCompleted, isFalse);
  });
}
