import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/data/models/ranking_board.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// The server reads behind the new ranking tab and badge surfaces.
///
/// Every read is a small RPC; no scoring or sorting happens on the phone.
class RankingRepository {
  /// The app-wide board for [classification] and [period].
  Future<List<RankingBoardRow>> fetchBoard({
    required RankingClassification classification,
    required RankingPeriod period,
    int limit = 100,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'get_ranking_board',
      params: <String, Object?>{
        'p_classification': classification.wire,
        'p_period': period.wire,
        'p_limit': limit,
        'p_offset': 0,
      },
    );
    if (data is! List<dynamic>) return const <RankingBoardRow>[];
    return <RankingBoardRow>[
      for (final row in data)
        RankingBoardRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The caller's own line on the same board.
  Future<RankingPosition?> fetchPosition({
    required RankingClassification classification,
    required RankingPeriod period,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_ranking_position',
      params: <String, Object?>{
        'p_classification': classification.wire,
        'p_period': period.wire,
      },
    );
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    if (row is! Map<String, Object?>) return null;
    return RankingPosition.fromJson(row);
  }

  /// The countdown facts for the active season.
  Future<RankingClock?> fetchClock(RankingPeriod period) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'ranking_season_clock',
      params: <String, Object?>{'p_period': period.wire},
    );
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    if (row is! Map<String, Object?>) return null;
    return RankingClock.fromJson(row);
  }

  /// All 16 badges with locked state and progress.
  Future<List<BadgeProgressData>> fetchBadgeStats() async {
    final data = await SupabaseService.client.rpc<Object?>('my_badge_stats');
    if (data is! List<dynamic>) return const <BadgeProgressData>[];
    return <BadgeProgressData>[
      for (final row in data)
        BadgeProgressData.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The caller's five-source lifetime points breakdown.
  Future<PointsSources> fetchPointsSources() async {
    final data = await SupabaseService.client.rpc<Object?>('my_points_sources');
    return _pointsSourcesFrom(data);
  }

  /// The caller's five-source breakdown for today in Asia/Damascus.
  Future<PointsSources> fetchTodayPointsSources() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_points_sources_today',
    );
    return _pointsSourcesFrom(data);
  }

  /// Reward detail rows for [period]: `today` or `all`.
  Future<List<PointsRewardDetail>> fetchRewardDetails(String period) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_points_reward_details',
      params: <String, Object?>{'p_period': period},
    );
    if (data is! List<dynamic>) return const <PointsRewardDetail>[];
    return <PointsRewardDetail>[
      for (final row in data)
        PointsRewardDetail.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Deduction detail rows for [period]: `today` or `all`.
  Future<List<PointsDeductionDetail>> fetchDeductionDetails(
    String period,
  ) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_points_deduction_details',
      params: <String, Object?>{'p_period': period},
    );
    if (data is! List<dynamic>) return const <PointsDeductionDetail>[];
    return <PointsDeductionDetail>[
      for (final row in data)
        PointsDeductionDetail.fromJson(row as Map<String, Object?>),
    ];
  }

  PointsSources _pointsSourcesFrom(Object? data) {
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    if (row is! Map<String, Object?>) {
      return const PointsSources(
        wird: 0,
        extra: 0,
        adhkar: 0,
        streak: 0,
        rewards: 0,
        total: 0,
      );
    }
    return PointsSources.fromJson(row);
  }

  /// Unshown badge celebrations, oldest first.
  Future<List<BadgeCelebrationData>> fetchPendingCelebrations() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_badge_celebrations',
    );
    if (data is! List<dynamic>) return const <BadgeCelebrationData>[];
    return <BadgeCelebrationData>[
      for (final row in data)
        BadgeCelebrationData.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Marks one celebration as shown on the server, so it never repeats.
  Future<void> markCelebrationShown(int id) async {
    await SupabaseService.client.rpc<Object?>(
      'mark_badge_celebration_shown',
      params: <String, Object?>{'p_id': id},
    );
  }
}
