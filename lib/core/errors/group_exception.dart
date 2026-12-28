/// User-facing group errors, mapped from the Postgres messages raised by the
/// group RPCs (see `supabase/migrations/*_phase_1_2_groups.sql`).
///
/// Lives in `core` so the data layer can throw it and the UI can map it to a
/// localized message, without the UI importing anything from `data`.
enum GroupError {
  /// The invite code is unknown, malformed, or no longer valid.
  invalidCode,

  /// The group already has the maximum of 10 members.
  groupFull,

  /// The user already belongs to the maximum of 5 groups as a member.
  tooManyGroups,

  /// The user already administers the maximum of 3 groups.
  tooManyAdminGroups,

  /// The user's personal page is ahead of every member of the target group.
  aheadOfGroup,

  /// The action requires the group admin (the owner or one of their admins).
  notAdmin,

  /// The action belongs to the group owner alone: promoting an admin,
  /// demoting one, or handing the group over.
  notOwner,

  /// An admin tried to remove another admin. Only the owner may.
  cannotRemoveAdmin,

  /// Nobody removes the owner: the owner hands the group over, or leaves.
  cannotRemoveOwner,

  /// The member being promoted is already an admin (or is the owner).
  targetAlreadyAdmin,

  /// The member being demoted is not an admin.
  targetNotAdmin,

  /// The owner cannot demote themselves out of ownership; handing the group
  /// over is how that is done.
  cannotDemoteOwner,

  /// The owner tried to hand the group to themselves.
  transferToSelf,

  /// The user is not a member of the group.
  notMember,

  /// The group name is empty or too long.
  invalidName,

  /// The number of pages per day is out of range.
  invalidPages,

  /// The page the wird starts from is outside the mushaf (1..604).
  invalidStartPage,

  /// The admin asked for more than the 10 members they may set themselves.
  /// Above that the server requires a member-limit request instead.
  limitRequiresRequest,

  /// A member-limit request arrived without a written reason.
  reasonRequired,

  /// A member-limit request for this group is already awaiting the app admin.
  requestPending,

  /// The requested member limit is outside the range a request may ask for.
  invalidLimit,

  /// The action requires the platform app admin (`profiles.is_app_admin`).
  notAppAdmin,

  /// The requested cap is below the group's current member count.
  limitBelowMembers,

  /// The group the dashboard asked about no longer exists.
  groupNotFound,

  /// The user the dashboard asked about no longer exists.
  userNotFound,

  /// The app admin tried to ban their own account.
  cannotBanSelf,

  /// An app admin cannot be banned from the dashboard.
  cannotBanAppAdmin,

  /// The app admin tried to warn another app admin.
  cannotWarnAppAdmin,

  /// The device could not reach the server at all (no connection, a timeout, a
  /// dropped socket). The one case where the app may honestly say «لا يوجد
  /// اتصال بالإنترنت» instead of blaming the server or the member.
  offline,

  /// The app admin tried to delete their own account from the panel.
  cannotDeleteSelf,

  /// An app admin's account is never deleted from the panel.
  cannotDeleteAppAdmin,

  /// The broadcast channel was neither in-app nor push.
  invalidChannel,

  /// A broadcast needs a title.
  titleRequired,

  /// A broadcast title is longer than the server allows.
  textTooLong,

  /// A member-limit decision carried a note longer than the 280-character
  /// ceiling the server enforces.
  messageTooLong,

  /// The member-limit request no longer exists.
  requestNotFound,

  /// The member-limit request has already been answered.
  requestNotPending,

  /// A warning or an announcement arrived with an empty body.
  bodyRequired,

  /// A warning or an announcement carries more text than the server allows.
  bodyTooLong,

  /// The admin tried to warn their own row.
  cannotWarnSelf,

  /// The group's owner/admin can never be warned.
  cannotWarnOwner,

  /// The member to warn is not a current member of the group.
  warningTargetMissing,

  /// The group already sent its two announcements for this Damascus day.
  announcementLimit,

  /// The account (or IP) is blocked by the app admin.
  accountBlocked,

  /// The account is suspended for a while: reading is allowed, every write is
  /// refused by the server until the window lapses or an app admin lifts it.
  accountSuspended,

  /// The user was banned from this group by its admin.
  banned,

  /// Too many wrong invite codes in an hour; the user must wait.
  tooManyAttempts,

  /// The member tried to encourage themselves — the button is never shown for
  /// your own row, so this is a bug guard rather than a real state.
  nudgeSelf,

  /// The member being encouraged turned «التشجيعات» off (Stage C).
  recipientMuted,

  /// The caller already encouraged this member today (Stage C: once a day).
  alreadyNudgedToday,

  /// This member has already been encouraged five times today, by everyone
  /// together (Stage C).
  recipientDailyLimit,

  /// The member has already finished today, so there is nothing to encourage.
  alreadyFinished,

  /// This group has bidding switched off, so no bid can be placed (PRD §6.4).
  biddingOff,

  /// This group has the freeze switched off, so one cannot be used here.
  freezeOff,

  /// This group has encouragement switched off (the button is hidden, so this
  /// is a backstop).
  encourageOff,

  /// A new khatmah can only start once the current round is complete: the
  /// server refuses `restart_khatmah` before page 604.
  khatmahNotFinished,

  /// Anything else.
  unknown,
}

/// Thrown by the group repository; the UI maps [error] to a message.
class GroupException implements Exception {
  /// Creates a [GroupException] for [error].
  const GroupException(this.error, {this.userPage, this.groupPage});

  /// The mapped error.
  final GroupError error;

  /// The caller's personal page when [error] is [GroupError.aheadOfGroup].
  final int? userPage;

  /// The target group's furthest page when [error] is
  /// [GroupError.aheadOfGroup].
  final int? groupPage;

  @override
  String toString() => 'GroupException(${error.name})';
}
