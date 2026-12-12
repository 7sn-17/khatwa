import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/l10n/app_localizations.dart';

/// One clean sentence for a refused bid or freeze (PRD §6.4, §7).
///
/// The server owns every rule — the feature switches, the khatmah's end, the
/// points balance — so each refusal is stated in the sheet it came from: never
/// a silent no-op, and never a sentence that blames the member's connection for
/// a server's answer.
String pointsErrorMessage(
  AppLocalizations l10n,
  PointsError error,
  String groupName,
) => switch (error) {
  PointsError.biddingOff => l10n.biddingOffDetail(groupName),
  PointsError.freezeOff => l10n.freezeOffDetail(groupName),
  PointsError.alreadyFinished => l10n.bidAlreadyFinished,
  // The assignment is not today's: nothing to change, and nothing to explain
  // beyond «this is not today's wird».
  PointsError.notToday => l10n.bidWrongDay,
  PointsError.khatmahComplete => l10n.bidKhatmahComplete,
  PointsError.wrongDay => l10n.bidWrongDay,
  PointsError.undoWirdFirst => l10n.bidUndoWirdFirst,
  PointsError.finishWirdFirst => l10n.bidFinishWirdFirst,
  PointsError.notEnoughPoints => l10n.freezeNotEnoughPoints(
    AppConstants.freezeCostPoints,
  ),
  PointsError.freezeAlreadyThisMonth => l10n.freezeAlreadyThisMonth,
  PointsError.freezeTooLate => l10n.freezeTooLate,
  PointsError.noAssignmentToday => l10n.freezeNoWirdYet,
  PointsError.noFreeze => l10n.freezeNoneAvailable,
  PointsError.notYours => l10n.errorGeneric,
  PointsError.offline => l10n.errorOffline,
  PointsError.unknown => l10n.errorGeneric,
};
