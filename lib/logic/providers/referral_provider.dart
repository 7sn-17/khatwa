import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/referral_stats.dart';
import 'package:khatwa/data/repositories/referral_repository.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/services/pending_referral_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'referral_provider.g.dart';

/// The referrals repository.
@Riverpod(keepAlive: true)
ReferralRepository referralRepository(Ref ref) => ReferralRepository();

/// The code a member entered while offline, waiting for a connection.
@Riverpod(keepAlive: true)
PendingReferralStore pendingReferralStore(Ref ref) =>
    PendingReferralStore(ref.watch(sharedPreferencesProvider));

/// The caller's own invitation facts: the code, who joined with it, how many of
/// them became readers, and what each invitation pays.
///
/// The member's own fact, so it is read like the rest of them — one small read,
/// refreshed by the screens that show it.
@riverpod
Future<ReferralStats> referralStats(Ref ref) =>
    ref.watch(referralRepositoryProvider).fetchStats();

/// How entering a code ended.
enum ReferralEntryStatus {
  /// Linked: both sides were paid, and the inviter was told.
  linked,

  /// The code does not exist (or was empty).
  invalid,

  /// That is the member's own code.
  ownCode,

  /// The member has already used someone's code.
  alreadyReferred,

  /// No connection: the code was kept and will be tried again.
  queued,

  /// Anything else the server refused.
  failed,
}

/// What [ReferralEntry.enter] answered.
typedef ReferralEntryResult = ({
  ReferralEntryStatus status,
  String inviterName,
  int points,
});

/// Enters an invitation code — the one path both the first-run prompt and the
/// leaderboard's help sheet use.
///
/// A code that cannot be sent is **kept**, not refused: the member typed
/// something real, and losing it because their connection dropped would be the
/// worst possible answer. Every other refusal is the server's, and each keeps
/// its own name so the UI can say one clean sentence.
@riverpod
class ReferralEntry extends _$ReferralEntry {
  @override
  void build() {}

  /// Enters [rawCode], normalising it the way the server does.
  Future<ReferralEntryResult> enter(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    if (code.length != AppConstants.referralCodeLength) {
      return (status: ReferralEntryStatus.invalid, inviterName: '', points: 0);
    }

    final store = ref.read(pendingReferralStoreProvider);
    try {
      final entered = await ref
          .read(referralRepositoryProvider)
          .enterCode(code);
      await store.write(null);
      ref.invalidate(referralStatsProvider);
      // Redeeming is a points write: refresh every surface that shows a
      // balance, not just the invitation card.
      KhatwaInvalidation.afterPoints(ref.invalidate);
      return (
        status: ReferralEntryStatus.linked,
        inviterName: entered.inviterName,
        points: entered.points,
      );
    } on ReferralException catch (error) {
      switch (error.error) {
        case ReferralError.offline:
          await store.write(code);
          return (
            status: ReferralEntryStatus.queued,
            inviterName: '',
            points: 0,
          );
        case ReferralError.invalidCode:
          return (
            status: ReferralEntryStatus.invalid,
            inviterName: '',
            points: 0,
          );
        case ReferralError.ownCode:
          return (
            status: ReferralEntryStatus.ownCode,
            inviterName: '',
            points: 0,
          );
        case ReferralError.alreadyReferred:
          return (
            status: ReferralEntryStatus.alreadyReferred,
            inviterName: '',
            points: 0,
          );
        case ReferralError.unknown:
          return (
            status: ReferralEntryStatus.failed,
            inviterName: '',
            points: 0,
          );
      }
    }
  }
}

/// Hands the waiting code over, and answers how many are still waiting.
///
/// Watched by the surfaces that can afford the request (the Profile hub and the
/// leaderboard's help sheet), so a code entered offline lands as soon as there
/// is a connection and the numbers behind it are re-read. A refusal that can
/// never succeed later — an unknown code, a used account — is dropped, or it
/// would be retried forever.
@riverpod
Future<int> pendingReferral(Ref ref) async {
  final store = ref.watch(pendingReferralStoreProvider);
  final code = store.read();
  if (code == null) return 0;

  try {
    await ref.read(referralRepositoryProvider).enterCode(code);
    await store.write(null);
    ref.invalidate(referralStatsProvider);
    KhatwaInvalidation.afterPoints(ref.invalidate);
    return 0;
  } on ReferralException catch (error) {
    if (error.error == ReferralError.offline) return 1;
    await store.write(null);
    return 0;
  } on Object {
    return 1;
  }
}
