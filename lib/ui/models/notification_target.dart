/// Where one inbox row takes the member when it is tapped.
///
/// A notification is not a route: the destinations it can name all live inside
/// the shell, so a tap travels as a **value** the shell consumes — the very
/// rule a tapped push follows (`OpenToday`, `OpenSuggestion`). This class is
/// only the decision of *which* of those roads a row takes.
class NotificationTarget {
  /// Creates a target.
  const NotificationTarget({
    this.groupId,
    this.openBoard = false,
    this.openReports = false,
    this.openRanking = false,
    this.openPointsDeductions = false,
  });

  /// The group's wird to open, when the notice is about a group.
  final String? groupId;

  /// Whether the notice is about «رأيك مسموع» and should open that board.
  final bool openBoard;

  /// Whether the notice is a new report for the application administration and
  /// should open the reports desk in the admin dashboard.
  final bool openReports;

  /// Whether the notice should switch to the live points ranking tab.
  final bool openRanking;

  /// Whether tapping the notice opens «مصدر النقاط» on the deductions detail.
  final bool openPointsDeductions;

  /// Whether a tap leads anywhere at all.
  ///
  /// A notice with no destination — a penalty, an app-wide announcement, an
  /// achievement — is still worth reading; it just does not need to move the
  /// member. Tapping it marks it read and stays put, which is honest, and far
  /// better than inventing a screen it has nothing to do with.
  bool get opensNothing =>
      groupId == null &&
      !openBoard &&
      !openReports &&
      !openRanking &&
      !openPointsDeductions;
}

/// The destination of a notification of [type], from the row's own fields.
///
/// Notices about «رأيك مسموع» go to that board, because they have nothing to do
/// with any group's wird. Every group event opens **that group's** Today — the
/// group travels on the row itself, so a tap can never land on whichever group
/// happened to be selected. Everything else stays where it is.
NotificationTarget notificationTarget(String type, {String? groupId}) {
  switch (type) {
    case 'suggestion_admin_reply':
    case 'suggestion_like':
    case 'admin_new_suggestion':
      return const NotificationTarget(openBoard: true);
    case 'report_received':
      // Reports belong to the application administration; the inbox notice
      // takes them to the one reports desk, never to a group's wird.
      return const NotificationTarget(openReports: true);
    case 'season_announcement':
      return const NotificationTarget(openRanking: true);
    case 'points_deduction':
    case 'points_deduction_admin':
      return const NotificationTarget(openPointsDeductions: true);
  }
  if (groupId != null) return NotificationTarget(groupId: groupId);
  return const NotificationTarget();
}
