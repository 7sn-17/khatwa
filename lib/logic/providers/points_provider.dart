import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/data/models/day_stat.dart';
import 'package:khatwa/data/models/global_rank_row.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/data/models/my_totals.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_clock.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/prayer/application/prayer_providers.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/services/group_day_store.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'points_provider.g.dart';

/// The points repository (bids and freezes).
@Riverpod(keepAlive: true)
PointsRepository pointsRepository(Ref ref) => PointsRepository();

/// Today's bids for a group (PRD §6.4) — the bidders row and every bid badge.
///
/// One tiny read: one row per bidder today, in **both** states, because an
/// unfinished bid is exactly the «مزايد ولم يُنهِ» state the design shows and
/// the leaderboard cannot express (it only counts completed bids). The read is
/// members-only server-side.
///
/// Finishing the wird does not complete a bid by itself: the screen confirms it
/// with `completeBid` (in the same press when a bid is pending), and whichever
/// write lands invalidates this, so the row and every badge are the server's.
@riverpod
class GroupBids extends _$GroupBids {
  bool _disposed = false;

  @override
  Future<List<GroupBid>> build(String groupId) async {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    ref.watch(offlineRevisionProvider);
    GroupDayStore? cache;
    OfflineSyncEngine? engine;
    try {
      cache = GroupDayStore(ref.watch(sharedPreferencesProvider));
      engine = ref.watch(offlineSyncProvider);
    } on Object {
      cache = null;
      engine = null;
    }
    final user = ref.watch(accountUserProvider);
    final offline = ref.watch(connectivityProvider) == false;
    List<GroupBid> rows;
    if (offline && cache != null) {
      rows = cache.readGroupBids(groupId) ?? const <GroupBid>[];
    } else {
      try {
        rows = await ref.read(pointsRepositoryProvider).fetchGroupBids(groupId);
        ref.read(connectivityProvider.notifier).markOnline();
        await cache?.writeGroupBids(groupId, rows);
      } on Object {
        final cached = cache?.readGroupBids(groupId);
        if (cached == null) rethrow;
        rows = cached;
      }
    }
    if (engine == null) return rows;
    return engine.applyBidOverlay(
      groupId,
      rows,
      userId: user?.id ?? '',
      displayName: user?.name ?? '',
      avatarUrl: user?.avatarUrl,
    );
  }

  /// Network-first reload for pull-to-refresh; throws on failure so the
  /// caller can tell the member and keep the old rows.
  Future<void> reload() async {
    final rows = await ref
        .read(pointsRepositoryProvider)
        .fetchGroupBids(groupId);
    ref.read(connectivityProvider.notifier).markOnline();
    GroupDayStore? cache;
    OfflineSyncEngine? engine;
    try {
      cache = GroupDayStore(ref.read(sharedPreferencesProvider));
      engine = ref.read(offlineSyncProvider);
    } on Object {
      cache = null;
      engine = null;
    }
    await cache?.writeGroupBids(groupId, rows);
    final user = ref.read(accountUserProvider);
    final result = engine == null
        ? rows
        : engine.applyBidOverlay(
            groupId,
            rows,
            userId: user?.id ?? '',
            displayName: user?.name ?? '',
            avatarUrl: user?.avatarUrl,
          );
    if (!_disposed) state = AsyncData(result);
  }
}

/// The caller's own lifetime totals (points and pages read) — one small read.
///
/// The Profile and the statistics screen show these instead of the prototype's
/// fixed numbers, and the numbers are the member's own: the server filters on
/// the caller.
@riverpod
Future<MyTotals> myTotals(Ref ref) =>
    ref.watch(pointsRepositoryProvider).fetchMyTotals();

/// The caller's own last [days] Damascus days, oldest first, across every
/// group (one small read).
///
/// The day count is the family key; the server clamps it to 1..366. One read
/// behind the statistics screen's consistency heatmap and pages chart.
@riverpod
Future<List<DayStat>> myStats(Ref ref, int days) =>
    ref.watch(pointsRepositoryProvider).fetchMyStats(days: days);

/// The caller's own adhkar consistency (Statistics/Profile), merged with any
/// local completion not yet confirmed by the server so home and statistics
/// can never disagree about today.
@Riverpod(keepAlive: true)
Future<AdhkarStats> myAdhkarStats(Ref ref) async {
  ref.watch(adhkarProgressRevisionProvider);
  final server = await ref.watch(pointsRepositoryProvider).fetchMyAdhkarStats();
  final controller = ref.read(prayerControllerProvider);
  final clock = adhkarWindowClockFor(controller);
  return mergeAdhkarStatsWithLocal(
    server,
    ref.read(adhkarProgressProvider),
    clock.now(),
    clock: clock,
  );
}

/// The caller's freeze counter (PRD §7): the real balance, the real price, and
/// whether buying is actually allowed right now.
///
/// Whether a freeze may be **used** today is the server's call at use time (the
/// wird has to still be unfinished), so this only reports what is stored.
@riverpod
Future<MyFreeze> myFreeze(Ref ref) =>
    ref.watch(pointsRepositoryProvider).fetchMyFreeze();

/// The app-wide ranking, as the server placed it, by one of three sorts:
/// all-time points, all-time khatmahs, or a period's points.
///
/// One precomputed read: an indexed lookup for the two all-time sorts, and a
/// few per-member day rows for a period. The screen never sorts or scores.
@riverpod
Future<List<GlobalRankRow>> globalLeaderboard(
  Ref ref,
  String sortBy,
  String period,
) => ref
    .watch(pointsRepositoryProvider)
    .fetchGlobalLeaderboard(sortBy: sortBy, period: period);

/// The caller's own line on the app-wide ranking.
@riverpod
Future<MyGlobalRank?> myGlobalRank(Ref ref, String sortBy, String period) => ref
    .watch(pointsRepositoryProvider)
    .fetchMyGlobalRank(sortBy: sortBy, period: period);

/// How many khatmahs a member finished as part of a group — an achievement the
/// profile shows beside the points, never points themselves.
@riverpod
Future<int> completedKhatmahs(Ref ref, String userId) =>
    ref.watch(pointsRepositoryProvider).fetchCompletedKhatmahs(userId);
