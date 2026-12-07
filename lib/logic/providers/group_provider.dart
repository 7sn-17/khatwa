import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'group_provider.g.dart';

/// The group repository.
@riverpod
GroupRepository groupRepository(Ref ref) => GroupRepository();

/// The signed-in user's active groups, plus the actions that change them.
@riverpod
class MyGroups extends _$MyGroups {
  @override
  Future<List<Group>> build() =>
      ref.watch(groupRepositoryProvider).fetchMyGroups();

  /// Creates a group and returns it.
  Future<Group> create({required String name, required int pagesPerDay}) async {
    final group = await ref
        .read(groupRepositoryProvider)
        .createGroup(name: name, pagesPerDay: pagesPerDay);
    await _refreshList();
    return group;
  }

  /// Joins a group by code and returns it.
  Future<Group> join(String code) async {
    final group = await ref
        .read(groupRepositoryProvider)
        .joinByCode(code.trim());
    await _refreshList();
    return group;
  }

  /// Leaves a group; an admin may pass a [successor].
  Future<void> leave(String groupId, {String? successor}) async {
    await ref
        .read(groupRepositoryProvider)
        .leaveGroup(groupId, successor: successor);
    ref
      ..invalidate(groupProvider(groupId))
      ..invalidate(groupDayProvider(groupId));
    await _refreshList();
  }

  /// Ends a group permanently.
  Future<void> end(String groupId) async {
    await ref.read(groupRepositoryProvider).endGroup(groupId);
    ref.invalidate(groupProvider(groupId));
    await _refreshList();
  }

  /// Regenerates the invite code and returns the new one.
  Future<String> regenerate(String groupId) async {
    final code = await ref
        .read(groupRepositoryProvider)
        .regenerateInviteCode(groupId);
    ref.invalidate(groupProvider(groupId));
    return code;
  }

  /// Changes the daily page count (applies from tomorrow — PRD §7.2).
  Future<void> changePages(String groupId, int pagesPerDay) async {
    await ref
        .read(groupRepositoryProvider)
        .updatePagesPerDay(groupId, pagesPerDay);
    ref.invalidate(groupProvider(groupId));
    await _refreshList();
  }

  /// Hands admin to another member.
  Future<void> transferAdmin(String groupId, String newAdminId) async {
    await ref.read(groupRepositoryProvider).transferAdmin(groupId, newAdminId);
    ref
      ..invalidate(groupProvider(groupId))
      ..invalidate(groupDayProvider(groupId));
  }

  Future<void> _refreshList() async {
    ref.invalidateSelf();
    await future;
  }
}

/// A single group by id.
@riverpod
Future<Group?> group(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchGroup(groupId);

/// A group's members for today: who finished, and the streak counts (PRD §8.3).
@riverpod
Future<List<GroupMemberDay>> groupDay(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchDayView(groupId);
