/// Why a bid or a freeze was refused (PRD §6.4, §7).
///
/// The server owns every rule — the feature switches, the seven-day window, the
/// one-freeze-a-month limit, the points balance — and answers with a named
/// refusal. This is only the name the UI needs to say **one clean sentence** in
/// the sheet it came from.
enum PointsError {
  /// This group has bidding switched off (PRD §6.4).
  biddingOff,

  /// This group has the freeze switched off.
  freezeOff,

  /// The wird is already finished today, so the bid can no longer change.
  alreadyFinished,

  /// That assignment is not today's.
  notToday,

  /// The khatmah has no pages left, so there is nothing to bid for.
  khatmahComplete,

  /// Fewer than 70 points: a freeze cannot be bought yet.
  notEnoughPoints,

  /// A freeze was already bought this month (one per month).
  freezeAlreadyThisMonth,

  /// There is no stored freeze to use.
  noFreeze,

  /// The wird is already finished or frozen, so a freeze comes too late.
  freezeTooLate,

  /// There is no assignment today in that group to freeze.
  noAssignmentToday,

  /// A finished bid cannot be cancelled — undo the wird first.
  undoWirdFirst,

  /// The wird is not finished yet, so there is nothing to confirm or record:
  /// extra reading has no value before it (§10.3).
  finishWirdFirst,

  /// The bid or assignment belongs to another day.
  wrongDay,

  /// The bid or assignment is not the caller's.
  notYours,

  /// The device could not reach the server at all (no connection, a timeout, a
  /// dropped socket). Distinguished from a server *answer* on purpose: this is
  /// the one case where the app may honestly say «لا يوجد اتصال بالإنترنت».
  offline,

  /// Anything else.
  unknown,
}

/// Thrown by the points repository; the UI maps [error] to a message.
class PointsException implements Exception {
  /// Creates a [PointsException] for [error].
  const PointsException(this.error);

  /// The mapped error.
  final PointsError error;

  @override
  String toString() => 'PointsException(${error.name})';
}
