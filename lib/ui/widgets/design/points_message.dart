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
  PointsError.khatmahComplete => l10n.bidKhatmahComplete,
  PointsError.wrongDay => l10n.bidWrongDay,
  PointsError.undoWirdFirst => l10n.bidUndoWirdFirst,
  PointsError.notEnoughPoints => l10n.freezeNotEnoughPoints(70),
  PointsError.freezeAlreadyThisMonth => l10n.freezeAlreadyThisMonth,
  PointsError.freezeTooLate => l10n.freezeTooLate,
  PointsError.noAssignmentToday => l10n.freezeNoWirdYet,
  PointsError.noFreeze => l10n.freezeNoneAvailable,
  PointsError.notYours => l10n.errorGeneric,
  PointsError.unknown => l10n.errorGeneric,
};
