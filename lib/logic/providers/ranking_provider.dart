import 'package:khatwa/data/models/badge_models.dart';
import 'package:khatwa/data/models/ranking_board.dart';
import 'package:khatwa/data/repositories/ranking_repository.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'ranking_provider.g.dart';

/// The ranking/badge repository.
@Riverpod(keepAlive: true)
RankingRepository rankingRepository(Ref ref) => RankingRepository();

/// One ranking board (classification + period), with the caller's own position
/// and the season clock fetched together.
@riverpod
Future<RankingBoardSnapshot> rankingBoard(
  Ref ref,
  ({RankingClassification classification, RankingPeriod period}) key,
) async {
  final repository = ref.watch(rankingRepositoryProvider);
  final effectivePeriod = key.classification == RankingClassification.streak
      ? RankingPeriod.allTime
      : key.period;
  final results = await Future.wait<Object?>(<Future<Object?>>[
    repository.fetchBoard(
      classification: key.classification,
      period: effectivePeriod,
    ),
    repository.fetchPosition(
      classification: key.classification,
      period: effectivePeriod,
    ),
    repository.fetchClock(effectivePeriod),
  ]);
  ref.read(connectivityProvider.notifier).markOnline();
  return RankingBoardSnapshot(
    rows: results[0]! as List<RankingBoardRow>,
    position: results[1] as RankingPosition?,
    clock: results[2] as RankingClock?,
  );
}

/// All 16 badges with locked state and progress (Statistics).
@riverpod
Future<List<BadgeProgressData>> badgeStats(Ref ref) =>
    ref.watch(rankingRepositoryProvider).fetchBadgeStats();

/// The five-source lifetime points breakdown (Statistics).
@riverpod
Future<PointsSources> pointsSources(Ref ref) =>
    ref.watch(rankingRepositoryProvider).fetchPointsSources();

/// The five-source points breakdown for today in Asia/Damascus (Statistics).
@riverpod
Future<PointsSources> pointsSourcesToday(Ref ref) =>
    ref.watch(rankingRepositoryProvider).fetchTodayPointsSources();

/// Reward detail rows (achievement/encouragement) for `today` or `all`.
@riverpod
Future<List<PointsRewardDetail>> pointsRewardDetails(Ref ref, String period) =>
    ref.watch(rankingRepositoryProvider).fetchRewardDetails(period);

/// Deduction detail rows (absence/freeze/adjustment) for `today` or `all`.
@riverpod
Future<List<PointsDeductionDetail>> pointsDeductionDetails(
  Ref ref,
  String period,
) => ref.watch(rankingRepositoryProvider).fetchDeductionDetails(period);

/// Pending server-queued badge celebrations; watched by the shell so a badge
/// earned on device or backfilled for an existing member pops on the next open.
@riverpod
Future<List<BadgeCelebrationData>> badgeCelebrations(Ref ref) =>
    ref.watch(rankingRepositoryProvider).fetchPendingCelebrations();
