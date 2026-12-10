import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/data/models/my_totals.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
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
/// Finishing the wird completes the member's own bid server-side, so a screen
/// never calls `complete_bid`; it only invalidates this.
@riverpod
Future<List<GroupBid>> groupBids(Ref ref, String groupId) =>
    ref.watch(pointsRepositoryProvider).fetchGroupBids(groupId);

/// The caller's own lifetime totals (points and pages read) — one small read.
///
/// The Profile and the statistics screen show these instead of the prototype's
/// fixed numbers, and the numbers are the member's own: the server filters on
/// the caller.
@riverpod
Future<MyTotals> myTotals(Ref ref) =>
    ref.watch(pointsRepositoryProvider).fetchMyTotals();

/// The caller's freeze counter (PRD §7): the real balance, the real price, and
/// whether buying is actually allowed right now.
///
/// Whether a freeze may be **used** today is the server's call at use time (the
/// wird has to still be unfinished), so this only reports what is stored.
@riverpod
Future<MyFreeze> myFreeze(Ref ref) =>
    ref.watch(pointsRepositoryProvider).fetchMyFreeze();
