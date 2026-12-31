import 'dart:async';

import 'package:khatwa/core/models/group_assignment_change.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_event.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/models/group_today_counts.dart';
import 'package:khatwa/data/models/join_result.dart';
import 'package:khatwa/data/models/khatmah.dart';
import 'package:khatwa/data/models/leaderboard_row.dart';
import 'package:khatwa/data/models/pending_join_request.dart';
import 'package:khatwa/data/models/public_group.dart';
import 'package:khatwa/data/repositories/group_realtime_repository.dart';
import 'package:khatwa/data/repositories/group_repository.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/push_provider.dart';
import 'package:khatwa/logic/services/group_day_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'group_provider.g.dart';

/// The group repository.
@Riverpod(keepAlive: true)
GroupRepository groupRepository(Ref ref) => GroupRepository();

/// Supabase Realtime for the group screens (PRD §15.3).
@riverpod
GroupRealtimeRepository groupRealtimeRepository(Ref ref) =>
    GroupRealtimeRepository();

/// The local cache for the day view and today's wird (PRD §15.4).
@Riverpod(keepAlive: true)
GroupDayStore groupDayStore(Ref ref) =>
    GroupDayStore(ref.watch(sharedPreferencesProvider));

/// The member ceiling above which a group carries no Realtime stream.
///
/// It is the same boundary the server uses for its push tiers (tiers 3–4 start
/// at 31 members): a big group's day view and ranking are pulled by hand, not
/// pushed to every phone. Kept in one place so the two can never drift.
const int kRealtimeMaxMembers = 30;

/// The group's assignment changes, pushed from the server: one channel per
/// group and no polling (PRD §15.3).
///
/// Above [kRealtimeMaxMembers] the stream is empty on purpose — the ranking and
/// the day view refresh on a pull instead, which is what keeps a large group's
/// Realtime traffic off the free plan.
@riverpod
Stream<GroupAssignmentChange> groupAssignmentChanges(Ref ref, String groupId) {
  final members = ref.watch(groupProvider(groupId)).value?.memberCount;
  if (members != null && members > kRealtimeMaxMembers) {
    return const Stream<GroupAssignmentChange>.empty();
  }
  return ref.watch(groupRealtimeRepositoryProvider).watch(groupId);
}

/// The signed-in user's active groups, plus the actions that change them.
///
/// Kept alive on purpose: its actions are called from the group screen, which
/// does not watch this provider. With autoDispose the notifier was disposed
/// mid-`await`, so the post-request `ref` use threw and the app showed an error
/// even though the server action had succeeded.
@Riverpod(keepAlive: true)
class MyGroups extends _$MyGroups {
  bool _disposed = false;

  @override
  Future<List<Group>> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    GroupDayStore? cache;
    try {
      cache = ref.watch(groupDayStoreProvider);
    } on Object {
      cache = null;
    }
    final cached = cache?.readMyGroups();
    if (cached != null) {
      // The saved groups paint the real Today/Groups screens immediately,
      // even on a cold offline launch; the fresh list replaces them silently
      // when the server answers.
      unawaited(_refreshFromServer(cache));
      return cached;
    }
    return await _loadFromServer(cache);
  }

  GroupDayStore? _readCache() {
    try {
      return ref.read(groupDayStoreProvider);
    } on Object {
      return null;
    }
  }

  Future<List<Group>> _loadFromServer(GroupDayStore? cache) async {
    final groups = await ref.read(groupRepositoryProvider).fetchMyGroups();
    ref.read(connectivityProvider.notifier).markOnline();
    await cache?.writeMyGroups(groups);
    return groups;
  }

  Future<void> _refreshFromServer(GroupDayStore? cache) async {
    try {
      final groups = await _loadFromServer(cache);
      if (!_disposed) state = AsyncData(groups);
    } on Object {
      // Keep the cached groups rather than replacing the screen with an error.
    }
  }

  /// Network-first reload for pull-to-refresh; throws on failure so the
  /// caller can tell the member instead of stopping silently.
  Future<void> reload() async {
    final cache = _readCache();
    final groups = await ref.read(groupRepositoryProvider).fetchMyGroups();
    ref.read(connectivityProvider.notifier).markOnline();
    await cache?.writeMyGroups(groups);
    if (!_disposed) state = AsyncData(groups);
  }

  /// Creates a group and returns it. [type] is private (default) or public;
  /// [joinPolicy] overrides the server default when the owner picked one
  /// (`approval` is the private default, `code` needs no moderator).
  ///
  /// [iconName], [cover] and [pictureUrl] are the look the owner picked on the
  /// Create Group screen. `create_group` does not take them, so — exactly like
  /// [joinPolicy] — they are written with one small `update_group` call right
  /// after the create (each null leaves the server's value untouched). The
  /// returned group is the row the server answered with, look included.
  Future<Group> create({
    required String name,
    required int pagesPerDay,
    GroupType type = GroupType.private,
    JoinPolicy? joinPolicy,
    String? iconName,
    int? cover,
    String? pictureUrl,
  }) async {
    final repository = ref.read(groupRepositoryProvider);
    var group = await repository.createGroup(
      name: name,
      pagesPerDay: pagesPerDay,
      type: type,
    );
    if (joinPolicy != null && joinPolicy != group.joinPolicy) {
      group = await repository.setJoinPolicy(group.id, joinPolicy);
    }
    if (iconName != null || cover != null || pictureUrl != null) {
      group = await repository.updateGroup(
        groupId: group.id,
        iconName: iconName,
        cover: cover,
        pictureUrl: pictureUrl,
      );
    }
    await _refreshList();
    return group;
  }

  /// Joins a group by code. Returns a **pending** result when the group needs
  /// moderator approval: a real request row now exists, so the caller's own
  /// request list is re-read (nothing else changes yet). A real join refreshes
  /// the membership list.
  Future<JoinByCodeResult> join(String code) async {
    final result = await ref
        .read(groupRepositoryProvider)
        .joinByCode(code.trim());
    if (result.pending) {
      ref.invalidate(myJoinRequestsProvider);
    } else {
      await _refreshList();
    }
    return result;
  }

  /// Withdraws the caller's own pending join request.
  ///
  /// Called from the waiting state, then the caller's request list is re-read
  /// so what a screen shows is the server's answer, never a local flag.
  Future<void> cancelJoinRequest(String requestId) async {
    await ref.read(groupRepositoryProvider).cancelJoinRequest(requestId);
    ref.invalidate(myJoinRequestsProvider);
  }

  /// Joins a **public** group from the discovery list — no code, no approval,
  /// straight in (PRD §6.2). The server still owns the rules (full, banned,
  /// too many groups) and refuses with a `GroupException`.
  Future<Group> joinPublic(String groupId) async {
    final group = await ref
        .read(groupRepositoryProvider)
        .joinPublicGroup(groupId);
    await _refreshList();
    return group;
  }

  /// Switches a group feature on or off (PRD §6.4, admin only).
  ///
  /// The server is the authority: it refuses the feature's own writes while the
  /// switch is off, so turning something off really stops it rather than only
  /// hiding it. The group row carries the switches, so the group screen follows
  /// on the next build.
  Future<Group> setFeature({
    required String groupId,
    bool? encourage,
    bool? bidding,
    bool? freeze,
    bool? ranking,
  }) async {
    final group = await ref
        .read(groupRepositoryProvider)
        .setGroupSettings(
          groupId,
          encourage: encourage,
          bidding: bidding,
          freeze: freeze,
          ranking: ranking,
        );
    // The switches live on the group row, which the group screen, today's
    // screen and the groups list all read — and that row is *cached* in
    // `myGroupsProvider` (kept alive for the whole session), so leaving it out
    // is what made a fresh switch invisible until a restart. Four toggles in a
    // row are four refetches of small, already-cached reads: the price of a
    // switch that never lies. A list with no live instance costs nothing.
    // (`self: false` — this method runs inside MyGroups, and a provider cannot
    // invalidate itself, so the group's own row is refreshed via
    // `invalidateSelf` below.)
    KhatwaInvalidation.afterGroup(ref.invalidate, groupId, self: false);
    ref.invalidateSelf();
    return group;
  }

  /// Starts a new khatmah round from page 1 (admin only, PRD §9): the finished
  /// round is archived by the server, so both the group row and the archive are
  /// re-read.
  Future<Group> restartKhatmah(String groupId) async {
    final group = await ref
        .read(groupRepositoryProvider)
        .restartKhatmah(groupId);
    // A new round restarts the pointer: the group row, the archive, today's
    // wird and every points surface move with it.
    KhatwaInvalidation.afterGroup(ref.invalidate, groupId, self: false);
    KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
    ref.invalidateSelf();
    return group;
  }

  /// Leaves a group; an admin may pass a [successor]. Leaving as the last
  /// member deletes the group server-side, so it just drops off the list.
  Future<void> leave(String groupId, {String? successor}) async {
    await ref
        .read(groupRepositoryProvider)
        .leaveGroup(groupId, successor: successor);
    await ref.read(groupDayStoreProvider).writeDayView(groupId, const []);
    await _refreshList();
  }

  /// Ends a group permanently (kept as `finished` history).
  Future<void> end(String groupId) async {
    await ref.read(groupRepositoryProvider).endGroup(groupId);
    ref.invalidate(groupProvider(groupId));
    await _refreshList();
  }

  /// Deletes a group for good (admin only), so it stops using storage
  /// (PRD §6.5, §3.2).
  Future<void> delete(String groupId) async {
    await ref.read(groupRepositoryProvider).deleteGroup(groupId);
    await ref.read(groupDayStoreProvider).writeDayView(groupId, const []);
    await _refreshList();
  }

  /// Regenerates the invite code and returns the new one.
  Future<String> regenerate(String groupId) async {
    final code = await ref
        .read(groupRepositoryProvider)
        .regenerateInviteCode(groupId);
    KhatwaInvalidation.afterGroup(ref.invalidate, groupId, self: false);
    ref.invalidateSelf();
    return code;
  }

  /// Changes the daily page count (applies from tomorrow — PRD §7.2).
  Future<void> changePages(String groupId, int pagesPerDay) async {
    await ref
        .read(groupRepositoryProvider)
        .updatePagesPerDay(groupId, pagesPerDay);
    KhatwaInvalidation.afterGroup(ref.invalidate, groupId, self: false);
    await _refreshList(groupId: groupId);
  }

  /// Hands admin to another member.
  Future<void> transferOwnership(String groupId, String memberId) async {
    await ref
        .read(groupRepositoryProvider)
        .transferOwnership(groupId, memberId);
    KhatwaInvalidation.afterGroup(ref.invalidate, groupId, self: false);
    ref.invalidateSelf();
  }

  Future<void> _refreshList({String? groupId}) async {
    // The caller's memberships changed, so every list that describes them is
    // stale: this list, the discovery page's per-card "member" state, and
    // today's counts (a group just joined or created has real members and a
    // real 0 finished — never a 0 that nothing measured). One helper, one small
    // call each, never a call per card (see KhatwaInvalidation).
    KhatwaInvalidation.afterMembership(
      ref.invalidate,
      groupId: groupId,
      self: false,
    );
    try {
      final cache = _readCache();
      final groups = await _loadFromServer(cache);
      if (!_disposed) state = AsyncData(groups);
    } on Object {
      // The write that brought us here *did* happen — the server answered.
      // Letting a re-read that fails afterwards throw turned a successful
      // create or join into «حدث خطأ» on a group that already existed (the
      // action was real; only the follow-up list read was not). The list is
      // re-read on the next visit anyway.
    }
  }
}

/// The public groups the discovery tab lists (PRD §6.2).
///
/// One small paged call for the whole page: `is_member` and `is_full` come on
/// each row, so nothing here grows with the number of cards. A join or a leave
/// invalidates it (see `MyGroups._refreshList`), which is what flips a card
/// from «انضم» to «عضو».
@riverpod
Future<List<PublicGroup>> publicGroups(Ref ref) =>
    ref.watch(groupRepositoryProvider).fetchPublicGroups();

/// The caller's own live join requests (a handful of rows).
///
/// One small read for the whole Groups tab: the requests a private group's
/// `approval` policy opened and the moderator has not answered yet. The waiting
/// state a screen shows is this server row — never a local "requested" flag —
/// and it is re-read after a request is made or withdrawn.
@riverpod
Future<List<PendingJoinRequest>> myJoinRequests(Ref ref) =>
    ref.watch(groupRepositoryProvider).fetchMyJoinRequests();

/// A group's finished khatmah rounds, newest first (PRD §9).
///
/// The live round is the group row's `khatmahNumber` plus its page pointer, so
/// this only pages the archive: a round's number, day and member count.
@riverpod
Future<List<Khatmah>> khatmahs(Ref ref, String groupId) =>
    ref.watch(groupRepositoryProvider).fetchKhatmahs(groupId);

/// A group's ranking for a period — `day`, `week` or `month` (PRD §8.5).
///
/// One small read for the whole tab: the server answers with every member's
/// place, pages and points for that period. The screen shows what it is given —
/// it never sorts, scales or scores locally.
@riverpod
Future<List<LeaderboardRow>> groupLeaderboard(
  Ref ref,
  String groupId,
  String period,
) => ref
    .watch(groupRepositoryProvider)
    .fetchLeaderboard(groupId, period: period);

/// A single group by id.
@riverpod
Future<Group?> group(Ref ref, String groupId) async {
  final group = await ref.watch(groupRepositoryProvider).fetchGroup(groupId);
  ref.read(connectivityProvider.notifier).markOnline();
  return group;
}

/// Today's member and done counts for the caller's groups — the Today screen's
/// groups card ("5/8 أنهوا" on each tile).
///
/// Deliberately one small server call for the whole card, never one
/// `group_day_view` per group: the free-plan rules forbid prefetching day views
/// (`docs/free-plan-exit-plan.md`). Finishing changes a count, so `TodayWird`
/// invalidates this right after a complete or an undo.
@riverpod
class GroupsToday extends _$GroupsToday {
  bool _disposed = false;

  @override
  Future<List<GroupTodayCounts>> build() async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    final cache = ref.watch(groupDayStoreProvider);
    try {
      final counts = await ref.read(groupRepositoryProvider).fetchGroupsToday();
      ref.read(connectivityProvider.notifier).markOnline();
      await cache.writeGroupsToday(counts);
      return counts;
    } on Object {
      final cached = cache.readGroupsToday();
      if (cached != null) return cached;
      rethrow;
    }
  }

  /// Network-first reload for pull-to-refresh; throws on failure so the
  /// caller can tell the member and keep the old counts.
  Future<void> reload() async {
    final counts = await ref.read(groupRepositoryProvider).fetchGroupsToday();
    ref.read(connectivityProvider.notifier).markOnline();
    final cache = ref.read(groupDayStoreProvider);
    await cache.writeGroupsToday(counts);
    if (!_disposed) state = AsyncData(counts);
  }
}

/// A group's members for today: who finished, and the streak counts (PRD §8.3).
///
/// Served from the local cache first (PRD §15.4) and refreshed in the
/// background, then kept in step by Realtime: when the server says a member
/// finished, the view is patched at once and one coalesced refresh follows for
/// the streak numbers (PRD §15.3). No polling.
@riverpod
class GroupDay extends _$GroupDay {
  Timer? _refreshTimer;
  bool _disposed = false;

  @override
  Future<List<GroupMemberDay>> build(String groupId) async {
    ref.onDispose(() {
      _disposed = true;
      _refreshTimer?.cancel();
    });

    // One channel per group; the event carries the row that changed.
    ref.listen(groupAssignmentChangesProvider(groupId), (previous, next) {
      final change = next.value;
      if (change == null) return;
      unawaited(_apply(change));
    });

    // A foreground notification about this group means the same thing.
    ref.listen(foregroundMessagesProvider, (previous, next) {
      if (next.value?.groupId == groupId) {
        ref
          ..invalidate(groupBidsProvider(groupId))
          ..invalidate(groupsTodayProvider);
        unawaited(_refresh());
      }
    });

    final cached = ref.watch(groupDayStoreProvider).readDayView(groupId);
    if (cached != null) {
      unawaited(_refresh());
      return cached;
    }
    return await _fetch();
  }

  /// Patches the view and the cache from a Realtime event, then coalesces one
  /// refresh so the streak numbers catch up.
  Future<void> _apply(GroupAssignmentChange change) async {
    final patched = await ref
        .read(groupDayStoreProvider)
        .patchDayView(groupId, change.userId, change.status);
    if (patched.isNotEmpty && !_disposed) state = AsyncData(patched);
    // A finish may also confirm that member's bid; refresh both the bidders
    // row and the Today group totals rather than leaving stale numbers.
    ref
      ..invalidate(groupBidsProvider(groupId))
      ..invalidate(groupsTodayProvider);
    _refreshTimer?.cancel();
    _refreshTimer = Timer(const Duration(seconds: 2), () {
      unawaited(_refresh());
    });
  }

  Future<List<GroupMemberDay>> _fetch() async {
    final members = await ref
        .read(groupRepositoryProvider)
        .fetchDayView(groupId);
    ref.read(connectivityProvider.notifier).markOnline();
    await ref.read(groupDayStoreProvider).writeDayView(groupId, members);
    return members;
  }

  /// Encourages a member who has not finished today (PRD §8.4).
  ///
  /// Returns how many nudges the caller may still send this member today
  /// (2 → 1 → 0). The server owns every rule — no self-nudge, none for a
  /// finished member, none for a non-member, at most twice a day — and the
  /// call is a pure notification: streaks and points are untouched, so the day
  /// view needs no refresh afterwards.
  Future<int> nudge(String userId) =>
      ref.read(groupRepositoryProvider).nudgeMember(groupId, userId);

  Future<void> _refresh() async {
    try {
      final members = await _fetch();
      if (!_disposed) state = AsyncData(members);
    } on Object {
      // Offline: the cached view is better than an error.
    }
  }

  /// Network-first reload for pull-to-refresh; throws on total offline failure
  /// so the caller knows the refresh did not land.
  Future<void> reload() async {
    final members = await _fetch();
    if (!_disposed) state = AsyncData(members);
  }
}

/// One loaded slice of a group's log: what is loaded, and whether the server
/// may still hold older events.
class GroupLogPage {
  /// Creates one slice.
  const GroupLogPage({required this.events, required this.hasMore});

  /// The events loaded so far, newest first.
  final List<GroupEvent> events;

  /// Whether the server may still hold older events.
  final bool hasMore;
}

/// A group's log, newest first, paged (PRD §9).
///
/// Every event is recorded by a trigger, so this reads history rather than
/// whatever a screen remembered to write. One small call loads the first page;
/// [loadMore] appends the next using the oldest loaded event's time as the
/// cursor. The sheet pages eight at a time inside what is loaded, so the server
/// is asked only when that page runs out — never one request per row.
@riverpod
class GroupLog extends _$GroupLog {
  /// How many events one call asks for (the server caps a call at 50).
  static const int pageSize = GroupRepository.logPageSize;

  bool _loadingMore = false;

  @override
  Future<GroupLogPage> build(String groupId) async {
    final events = await ref
        .watch(groupRepositoryProvider)
        .fetchGroupLog(groupId);
    ref.read(connectivityProvider.notifier).markOnline();
    return GroupLogPage(events: events, hasMore: events.length >= pageSize);
  }

  /// Network-first reload for pull-to-refresh; throws on failure so the
  /// caller can tell the member and keep the loaded rows.
  Future<void> reload() async {
    final events = await ref
        .read(groupRepositoryProvider)
        .fetchGroupLog(groupId);
    ref.read(connectivityProvider.notifier).markOnline();
    state = AsyncData(
      GroupLogPage(events: events, hasMore: events.length >= pageSize),
    );
  }

  /// Appends the next (older) page. Returns whether anything was added.
  Future<bool> loadMore() async {
    final current = state.value;
    if (_loadingMore ||
        current == null ||
        current.events.isEmpty ||
        !current.hasMore) {
      return false;
    }
    _loadingMore = true;
    try {
      final page = await ref
          .read(groupRepositoryProvider)
          .fetchGroupLog(groupId, before: current.events.last.createdAt);
      state = AsyncData<GroupLogPage>(
        GroupLogPage(
          events: <GroupEvent>[...current.events, ...page],
          hasMore: page.length >= pageSize,
        ),
      );
      return page.isNotEmpty;
    } finally {
      _loadingMore = false;
    }
  }
}
