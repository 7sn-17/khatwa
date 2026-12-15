/// User-facing wird errors, mapped from the Postgres messages raised by the
/// Phase 1.3 RPCs (see `supabase/migrations/*_phase_1_3_daily_wird.sql`).
///
/// Lives in `core` so the data layer can throw it and the UI can map it to a
/// localized message, without the UI importing anything from `data`.
enum WirdError {
  /// The assignment belongs to another user.
  notYours,

  /// The assignment's day has ended: it can no longer be finished.
  wrongDay,

  /// Undo is no longer allowed (past midnight on the same day).
  undoAfterMidnight,

  /// The idempotency key is missing or malformed.
  invalidKey,

  /// The caller is not signed in.
  notAuthenticated,

  /// The account is suspended for a while: the server refused the write.
  suspended,

  /// Anything else.
  unknown,
}

/// Thrown by the wird repository; the UI maps [error] to a message.
class WirdException implements Exception {
  /// Creates a [WirdException] for [error].
  const WirdException(this.error);

  /// The mapped error.
  final WirdError error;

  @override
  String toString() => 'WirdException(${error.name})';
}
