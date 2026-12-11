import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/models/group_role.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/logic/services/group_day_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;
  late GroupDayStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    store = GroupDayStore(preferences);
  });

  const members = [
    GroupMemberDay(
      userId: 'u1',
      displayName: 'U1',
      role: GroupRole.admin,
      personalStreak: 4,
      groupStreak: 3,
      status: DayStatus.finished,
      startPage: 1,
      endPage: 2,
    ),
    GroupMemberDay(
      userId: 'u2',
      displayName: 'U2',
      role: GroupRole.member,
      personalStreak: 0,
      groupStreak: 3,
      status: DayStatus.pending,
    ),
  ];

  test('the day view round-trips through the cache', () async {
    await store.writeDayView('g1', members);

    final read = store.readDayView('g1');
    expect(read, isNotNull);
    expect(read, hasLength(2));
    expect(read!.first.userId, 'u1');
    expect(read.first.status, DayStatus.finished);
    expect(read.first.startPage, 1);
    expect(read.last.status, DayStatus.pending);
    expect(read.last.groupStreak, 3);
  });

  test('patchDayView changes only the named member', () async {
    await store.writeDayView('g1', members);

    final patched = await store.patchDayView('g1', 'u2', DayStatus.finished);

    expect(patched.first.status, DayStatus.finished); // untouched
    expect(patched.last.status, DayStatus.finished); // patched
    expect(store.readDayView('g1')!.last.status, DayStatus.finished);
  });

  test('patchDayView on an uncached group returns nothing', () async {
    final patched = await store.patchDayView('g1', 'u1', DayStatus.finished);
    expect(patched, isEmpty);
  });

  test("today's wird round-trips, and null clears it", () async {
    final assignment = DailyAssignment(
      id: 'a1',
      groupId: 'g1',
      userId: 'u1',
      assignmentDate: DateTime(2026, 12, 8),
      startPage: 1,
      endPage: 2,
      status: AssignmentStatus.pending,
    );

    await store.writeAssignment('g1', assignment);
    final read = store.readAssignment('g1');
    expect(read?.id, 'a1');
    expect(read?.status, AssignmentStatus.pending);
    expect(read?.assignmentDate, DateTime(2026, 12, 8));

    await store.writeAssignment('g1', null);
    expect(store.readAssignment('g1'), isNull);
  });

  test('clear forgets every group', () async {
    await store.writeDayView('g1', members);
    await store.writeAssignment('g1', null);
    await store.writeAssignment(
      'g2',
      DailyAssignment(
        id: 'a2',
        groupId: 'g2',
        userId: 'u1',
        assignmentDate: DateTime(2026, 12, 8),
        startPage: 3,
        endPage: 4,
        status: AssignmentStatus.pending,
      ),
    );

    await store.clear();

    expect(store.readDayView('g1'), isNull);
    expect(store.readAssignment('g2'), isNull);
  });
}
