/// Why an app-wide report was refused, in the app's own words.
///
/// The server speaks these names (`report_user_global` in
/// `supabase/migrations/20261215120000_global_reports.sql`) and the screen
/// turns each into one clean sentence. Anything unrecognised is [unknown] —
/// never a message the member cannot act on.
enum ReportError {
  /// Five reports in a Damascus day is the cap.
  limit,

  /// A suspended account cannot write, and filing is a write.
  suspended,

  /// The member no longer exists.
  targetMissing,

  /// The caller tapped before signing in, or the session expired.
  notSignedIn,

  /// No connection, or something the app does not have a sentence for.
  unknown,
}

/// Raised by the reports repository, mapped to a message by the screen.
class ReportException implements Exception {
  /// Creates the exception with the server's own cause.
  const ReportException(this.error);

  /// What went wrong.
  final ReportError error;

  @override
  String toString() => 'ReportException(${error.name})';
}
