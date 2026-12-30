import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/data/models/day_stat.dart';
import 'package:khatwa/data/models/global_rank_row.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/models/my_freeze.dart';
import 'package:khatwa/data/models/my_totals.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Bidding and freezes (PRD §6.4, §7), through the RPCs that own the rules.
///
/// `bids` and `freezes` are private — RLS on, no grant to `authenticated` — so
/// every read and write here is a named function, and a refusal comes back as a
/// [PointsError] the sheet can state in one sentence.
///
/// **A mazayada takes its own second request.** Finishing the wird does not
/// complete a bid: the screen confirms the day's open sessions with
/// [completeMazayada] right after (the wird screen does it in the same press,
/// «أنهيت وردي ومزايدتي»), and the server refuses until the wird is finished.
/// Keeping it a separate RPC is what lets the bid pages score on their own
/// `completed_at`. The reader's own session skips the pledge altogether: it
/// records what was really read, once, with [recordMazayada].
class PointsRepository {
  /// The app-wide ranking, by one of three sorts:
  ///
  ///   * `total_points` — all-time points across every group;
  ///   * `khatmahs` — all-time finished khatmahs across every group;
  ///   * `periodic_points` — points in [period] (`day`, `week`, `month`).
  ///
  /// One small precomputed read: an indexed lookup in the all-time rollup, or a
  /// handful of per-member day rows for a period. Never the reading history.
  Future<List<GlobalRankRow>> fetchGlobalLeaderboard({
    required String sortBy,
    String? period,
    int limit = 50,
    int offset = 0,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'get_global_leaderboard',
      params: <String, Object?>{
        'p_sort_by': sortBy,
        'p_period': period,
        'p_limit': limit,
        'p_offset': offset,
      },
    );
    if (data is! List<dynamic>) return const <GlobalRankRow>[];
    return <GlobalRankRow>[
      for (final row in data)
        GlobalRankRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The caller's own line on the app-wide ranking, for the «ترتيبك» card when
  /// they are not on the loaded page. Same three sorts as the board.
  Future<MyGlobalRank?> fetchMyGlobalRank({
    required String sortBy,
    String? period,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_global_rank',
      params: <String, Object?>{'p_sort_by': sortBy, 'p_period': period},
    );
    if (data is! List<dynamic> || data.isEmpty) return null;
    return MyGlobalRank.fromJson(data.first as Map<String, Object?>);
  }

  /// How many khatmahs this member finished as part of a group
  /// (`khatmah_members`, written when a round is archived).
  ///
  /// The server allows the member, a group-mate, and the app admin; anyone else
  /// is refused there, not here.
  Future<int> fetchCompletedKhatmahs(String userId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'user_completed_khatmahs',
      params: <String, Object?>{'p_user': userId},
    );
    return (data as num?)?.toInt() ?? 0;
  }

  /// Today's bids for a group, members only.
  ///
  /// One tiny read — one row per bidder today — behind every bidders row and
  /// every badge, in both states.
  Future<List<GroupBid>> fetchGroupBids(String groupId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'group_bids',
      params: <String, Object?>{'p_group': groupId},
    );
    if (data is! List<dynamic>) return const <GroupBid>[];
    return <GroupBid>[
      for (final row in data) GroupBid.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Places or changes the caller's bid on today's assignment (PRD §6.4).
  ///
  /// The server clamps the pages to what the khatmah still holds and refuses a
  /// bid on a finished wird, so the sheet never has to guess those.
  ///
  /// Nothing is decoded from the answer on purpose: `place_bid` answers with
  /// the `bids` table's own row, while every screen reads a bid through
  /// `group_bids` — the shape that carries the bidder's name and `is_me`.
  /// Decoding the write's row as a [GroupBid] is exactly what used to throw
  /// *after* a bid that had already been stored, so the app reported a failure
  /// for a bid that was really placed.
  Future<void> placeBid({
    required String assignmentId,
    required int extraPages,
    DateTime? clientTime,
  }) async {
    await _rpc('place_bid', <String, Object?>{
      'p_assignment': assignmentId,
      'p_extra_pages': extraPages,
      'p_client_time': clientTime?.toUtc().toIso8601String(),
    });
  }

  /// Confirms **every** mazayada session still open on the assignment — the
  /// «أنهيت مزايدتي» step. One call on purpose: a day can hold several
  /// sessions, and a press has to answer for all of them — the confirmation
  /// claims exactly what it confirmed.
  ///
  /// Idempotent: a second call has nothing to confirm and answers 0.
  Future<int> completeMazayada(
    String assignmentId, {
    DateTime? clientTime,
  }) async {
    final data = await _rpc('complete_mazayada', <String, Object?>{
      'p_assignment': assignmentId,
      'p_client_time': clientTime?.toUtc().toIso8601String(),
    });
    return (data as num?)?.toInt() ?? 0;
  }

  /// Records one **measured** mazayada session: the pages the reader really
  /// showed (the server keeps only what is new, above the member's own
  /// pointer), when it began, and the key that makes a retry the same session.
  ///
  /// Answers the pages the server recorded, or null when it found nothing new
  /// (`nothing_new`) — an honest "there was no session here", not a failure.
  Future<int?> recordMazayada({
    required String assignmentId,
    required List<int> pages,
    required DateTime startedAt,
    required String idempotencyKey,
  }) async {
    try {
      final data = await SupabaseService.client.rpc<Object?>(
        'record_mazayada_session',
        params: <String, Object?>{
          'p_assignment': assignmentId,
          'p_pages': pages,
          'p_started_at': startedAt.toUtc().toIso8601String(),
          'p_idempotency_key': idempotencyKey,
        },
      );
      final row = data is List ? (data.isEmpty ? null : data.first) : data;
      if (row is Map<String, Object?>) {
        return (row['extra_pages'] as num?)?.toInt() ?? pages.length;
      }
      return pages.length;
    } on PostgrestException catch (error) {
      if (error.message.contains('nothing_new')) return null;
      throw PointsException(_mapError(error.message));
    } on TimeoutException {
      throw const PointsException(PointsError.offline);
    } on SocketException {
      throw const PointsException(PointsError.offline);
    } on http.ClientException {
      throw const PointsException(PointsError.offline);
    }
  }

  /// Cancels the caller's own bid (only while it is still open, today).
  Future<void> cancelBid(String bidId, {DateTime? clientTime}) async {
    await _rpc('cancel_bid', <String, Object?>{
      'p_bid': bidId,
      'p_client_time': clientTime?.toUtc().toIso8601String(),
    });
  }

  /// The caller's own lifetime totals — points and pages read (one small read).
  ///
  /// The ledger is private, so this is the only way a member can see their own
  /// numbers; it is what the Profile's quick stats and the statistics screen
  /// show instead of the prototype's fixed values.
  Future<MyTotals> fetchMyTotals() async {
    final data = await SupabaseService.client.rpc<Object?>('my_totals');
    final row = data is List ? data.first : data;
    return MyTotals.fromJson(row! as Map<String, Object?>);
  }

  /// The caller's own last [days] Damascus days, oldest first, across every
  /// group (one small read).
  ///
  /// The server clamps [days] to 1..366, so the screen never has to. Like
  /// [fetchMyTotals] this exists because the ledger is private: it is the only
  /// way a member can see their own history, and it is what the statistics
  /// screen's heatmap and pages chart read.
  Future<List<DayStat>> fetchMyStats({int days = 180}) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_stats',
      params: <String, Object?>{'p_days': days},
    );
    if (data is! List<dynamic>) return const <DayStat>[];
    return <DayStat>[
      for (final row in data) DayStat.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The caller's own morning/evening adhkar streaks and completed days.
  ///
  /// One small read over the member's real recorded items, computed on the
  /// server's Damascus day boundaries.
  Future<AdhkarStats> fetchMyAdhkarStats() async {
    final data = await SupabaseService.client.rpc<Object?>('my_adhkar_stats');
    final row = data is List ? data.first : data;
    return AdhkarStats.fromJson(row! as Map<String, Object?>);
  }

  /// The caller's freeze counter: balance, price, stored freezes, buyable.
  Future<MyFreeze> fetchMyFreeze() async {
    final data = await SupabaseService.client.rpc<Object?>('my_freeze');
    final row = data is List ? data.first : data;
    return MyFreeze.fromJson(row! as Map<String, Object?>);
  }

  /// Buys a freeze for 70 points — one per month, one stored (PRD §7).
  Future<void> buyFreeze() async {
    await _rpc('buy_freeze', const <String, Object?>{});
  }

  /// Uses the stored freeze on the caller's assignment in [groupId], protecting
  /// the personal and group streak for today.
  Future<void> useFreeze(String groupId) async {
    await _rpc('use_freeze', <String, Object?>{'p_group': groupId});
  }

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw PointsException(_mapError(error.message));
    } on TimeoutException {
      throw const PointsException(PointsError.offline);
    } on SocketException {
      throw const PointsException(PointsError.offline);
    } on http.ClientException {
      // A dropped connection or a truncated response: the device never got an
      // answer, so this is offline, not a refusal.
      throw const PointsException(PointsError.offline);
    }
  }

  /// The server's refusals, named after the rules they enforce.
  static PointsError _mapError(String message) {
    if (message.contains('bidding_off')) return PointsError.biddingOff;
    if (message.contains('freeze_off')) return PointsError.freezeOff;
    if (message.contains('already_finished')) {
      return PointsError.alreadyFinished;
    }
    if (message.contains('khatmah_complete')) {
      return PointsError.khatmahComplete;
    }
    if (message.contains('not_enough_points')) {
      return PointsError.notEnoughPoints;
    }
    if (message.contains('freeze_already_this_month')) {
      return PointsError.freezeAlreadyThisMonth;
    }
    if (message.contains('freeze_too_late')) return PointsError.freezeTooLate;
    if (message.contains('no_assignment_today')) {
      return PointsError.noAssignmentToday;
    }
    if (message.contains('no_freeze')) return PointsError.noFreeze;
    if (message.contains('undo_wird_first')) return PointsError.undoWirdFirst;
    // A bid that already counted is a fact: undo the wird to change it.
    if (message.contains('bid_already_completed')) {
      return PointsError.undoWirdFirst;
    }
    if (message.contains('bid_not_active')) return PointsError.alreadyFinished;
    if (message.contains('finish_wird_first')) {
      return PointsError.finishWirdFirst;
    }
    if (message.contains('not_today') || message.contains('wrong_day')) {
      return PointsError.wrongDay;
    }
    if (message.contains('not_your')) return PointsError.notYours;
    return PointsError.unknown;
  }
}
