import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/admin_limit_request.dart';
import 'package:khatwa/data/repositories/app_admin_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'app_admin_provider.g.dart';

/// The app admin's repository.
@Riverpod(keepAlive: true)
AppAdminRepository appAdminRepository(Ref ref) => AppAdminRepository();

/// Whether the signed-in user is the platform app admin — a **server** fact
/// (`my_app_admin`), so the entry point can never be drawn from local state.
///
/// The screen tolerates a failure: an unreadable flag means "not the admin",
/// and no row appears, which is the honest default.
@riverpod
Future<bool> myAppAdmin(Ref ref) =>
    ref.watch(appAdminRepositoryProvider).isAppAdmin();

/// One page of a dashboard list, plus what the next page needs.
class AdminListState<T> {
  /// Creates a page of results.
  const AdminListState({
    this.items = const <Never>[],
    this.hasMore = false,
    this.loadingMore = false,
    this.search = '',
  });

  /// The rows loaded so far, in the server's order.
  final List<T> items;

  /// Whether the server has another page.
  final bool hasMore;

  /// Whether a further page is in flight (the footer shows a spinner).
  final bool loadingMore;

  /// The search the rows answer, so a stale page can never be shown against a
  /// newer query.
  final String search;

  /// The same page state with some fields replaced.
  AdminListState<T> copyWith({
    List<T>? items,
    bool? hasMore,
    bool? loadingMore,
    String? search,
  }) => AdminListState<T>(
    items: items ?? this.items,
    hasMore: hasMore ?? this.hasMore,
    loadingMore: loadingMore ?? this.loadingMore,
    search: search ?? this.search,
  );
}

/// The headline numbers: one lightweight read of the `admin_stats` row.
///
/// Read when the statistics section is first shown and again only on a manual
/// refresh — never polled, never on a timer.
@riverpod
Future<AdminStats?> appAdminStats(Ref ref) =>
    ref.watch(appAdminRepositoryProvider).fetchStats();

/// The pending-request count for the menu badge: one small queue read, once
/// per dashboard open.
@riverpod
Future<int> appAdminPendingCount(Ref ref) async {
  final rows = await ref.watch(appAdminRepositoryProvider).fetchLimitRequests();
  return rows.length;
}

/// The groups list: server-side search, incremental pages, and in-place
/// updates so a limit change never costs a reload.
@riverpod
class AppAdminGroups extends _$AppAdminGroups {
  static const int _pageSize = 20;

  @override
  Future<AdminListState<AdminGroupRow>> build() async {
    final rows = await ref.watch(appAdminRepositoryProvider).fetchGroups();
    return AdminListState<AdminGroupRow>(
      items: rows,
      hasMore: rows.length == _pageSize,
    );
  }

  /// Runs a new search. The caller debounces it; this replaces the list, so a
  /// stale page can never appear under a newer query.
  Future<void> search(String query) async {
    final current = state.value;
    if (current != null && current.search == query) return;
    state = const AsyncValue<AdminListState<AdminGroupRow>>.loading();
    state = await AsyncValue.guard(() async {
      final rows = await ref
          .read(appAdminRepositoryProvider)
          .fetchGroups(search: query);
      return AdminListState<AdminGroupRow>(
        items: rows,
        hasMore: rows.length == _pageSize,
        search: query,
      );
    });
  }

  /// Appends the next page, once (a second call while one is in flight is
  /// ignored, so a fast scroll cannot double-load).
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncValue<AdminListState<AdminGroupRow>>.data(
      current.copyWith(loadingMore: true),
    );
    final rows = await ref
        .read(appAdminRepositoryProvider)
        .fetchGroups(search: current.search, offset: current.items.length);
    state = AsyncValue<AdminListState<AdminGroupRow>>.data(
      current.copyWith(
        items: <AdminGroupRow>[...current.items, ...rows],
        hasMore: rows.length == _pageSize,
        loadingMore: false,
      ),
    );
  }

  /// Re-reads the first page.
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// Replaces one row in place — the settled limit after an override, or drops
  /// the row after a delete. No request is made.
  void replaceGroup(
    String groupId, {
    AdminGroupRow? row,
    bool removed = false,
  }) {
    final current = state.value;
    if (current == null) return;
    final next = <AdminGroupRow>[];
    for (final group in current.items) {
      if (group.id != groupId) {
        next.add(group);
      } else if (!removed) {
        next.add(row ?? group);
      }
    }
    state = AsyncValue<AdminListState<AdminGroupRow>>.data(
      current.copyWith(items: next),
    );
  }
}

/// The users list, with the same paging and in-place updates as the groups.
@riverpod
class AppAdminUsers extends _$AppAdminUsers {
  static const int _pageSize = 20;

  @override
  Future<AdminListState<AdminUserRow>> build() async {
    final rows = await ref.watch(appAdminRepositoryProvider).fetchUsers();
    return AdminListState<AdminUserRow>(
      items: rows,
      hasMore: rows.length == _pageSize,
    );
  }

  /// Runs a new search (debounced by the caller).
  Future<void> search(String query) async {
    final current = state.value;
    if (current != null && current.search == query) return;
    state = const AsyncValue<AdminListState<AdminUserRow>>.loading();
    state = await AsyncValue.guard(() async {
      final rows = await ref
          .read(appAdminRepositoryProvider)
          .fetchUsers(search: query);
      return AdminListState<AdminUserRow>(
        items: rows,
        hasMore: rows.length == _pageSize,
        search: query,
      );
    });
  }

  /// Appends the next page, once.
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncValue<AdminListState<AdminUserRow>>.data(
      current.copyWith(loadingMore: true),
    );
    final rows = await ref
        .read(appAdminRepositoryProvider)
        .fetchUsers(search: current.search, offset: current.items.length);
    state = AsyncValue<AdminListState<AdminUserRow>>.data(
      current.copyWith(
        items: <AdminUserRow>[...current.items, ...rows],
        hasMore: rows.length == _pageSize,
        loadingMore: false,
      ),
    );
  }

  /// Re-reads the first page.
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// Flips one user's ban state in place, so the card swaps its action with no
  /// reload.
  void markBanned(String userId, bool banned) {
    final current = state.value;
    if (current == null) return;
    final next = <AdminUserRow>[
      for (final user in current.items)
        if (user.id == userId) user.withBanned(banned) else user,
    ];
    state = AsyncValue<AdminListState<AdminUserRow>>.data(
      current.copyWith(items: next),
    );
  }

  /// Replaces one user's manual verification badge in place.
  void markVerificationBadge(String userId, String badge) {
    final current = state.value;
    if (current == null) return;
    final next = <AdminUserRow>[
      for (final user in current.items)
        if (user.id == userId) user.withVerificationBadge(badge) else user,
    ];
    state = AsyncValue<AdminListState<AdminUserRow>>.data(
      current.copyWith(items: next),
    );
  }

  /// Drops a user whose account was just deleted — no reload, no phantom row.
  ///
  /// The row is gone from the server, so re-reading the page would silently
  /// shift everything up; removing it in place is what the admin just did.
  void markDeleted(String userId) {
    final current = state.value;
    if (current == null) return;
    final next = <AdminUserRow>[
      for (final user in current.items)
        if (user.id != userId) user,
    ];
    state = AsyncValue<AdminListState<AdminUserRow>>.data(
      current.copyWith(items: next),
    );
  }
}

/// The member-limit queue with **every** state, read once and filtered on the
/// client — so switching filter or typing in the search costs no traffic.
@riverpod
Future<List<AdminLimitRequest>> appAdminRequests(Ref ref) =>
    ref.watch(appAdminRepositoryProvider).fetchLimitRequests(status: null);

/// One group's roster, read only when the app admin opens that group.
@riverpod
Future<List<AdminGroupMemberRow>> appAdminGroupMembers(
  Ref ref,
  String groupId,
) => ref.watch(appAdminRepositoryProvider).fetchGroupMembers(groupId);
