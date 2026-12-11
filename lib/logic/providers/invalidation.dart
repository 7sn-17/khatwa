import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/logic/providers/admin_provider.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/notification_prefs_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_controller.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';

/// Every `invalidate` the app needs after a write, in one place.
///
/// **Why this file exists.** The four tabs live in an `IndexedStack` that is
/// built once (`lib/core/router/app_router.dart`), so the Today, Groups and
/// Ranking tabs stay subscribed for the whole session. An auto-disposed
/// provider underneath them therefore *never* disposes on a tab switch: it
/// keeps showing whatever it read last until something invalidates it. A single
/// missing invalidate is invisible in review and reaches the member as "the app
/// lies until you restart it" — the exact bug class this file removes.
///
/// **The rule:** every mutation calls the helper for what it changed, right
/// after the server confirms it —
///
/// * [afterPoints] — the member's own points/pages/streak moved (a wird
///   completed or undone, a bid completed or cancelled, a freeze bought or
///   used);
/// * [afterIdentity] — the member's own name or photo changed;
/// * [afterGroup] — a group's own row changed (name, picture, colour, pages,
///   switches, invite code, khatmah round, membership);
/// * [afterAdminDecision] — an app-admin decision moved the platform counters.
///
/// Providers of the same family are invalidated as a family: `ref.invalidate`
/// accepts a whole family and drops every parameter it holds, which is what a
/// name change needs (the member is drawn in *every* group's rows).
///
/// The import graph is deliberately circular (this file names the providers,
/// and the controllers call these helpers). Dart resolves that at compile time
/// and there is no load-time cycle here — nothing is initialised at the top
/// level.
abstract final class KhatwaInvalidation {
  /// After anything that changes the member's own points, pages or streak.
  ///
  /// [groupId] adds the per-group surfaces: the bidders row, the group's
  /// ranking, the day view's streaks, the week strip, today's wird and the
  /// shell's «أنهوا» counters. Pass `includeWird: false` from inside
  /// `TodayWird` itself, which has just put the server's own row into its state
  /// and does not need a refetch of what it is holding.
  static void afterPoints(Ref ref, {String? groupId, bool includeWird = true}) {
    ref
      // The member's own totals: the lifetime points on the Profile card, the
      // statistics screen, the freeze balance and the khatmah count.
      ..invalidate(myTotalsProvider)
      ..invalidate(myStatsProvider)
      ..invalidate(myFreezeProvider)
      ..invalidate(completedKhatmahsProvider)
      // Both app-wide boards, and the member's own line on them — placement is
      // by period points, so a single wird moves them.
      ..invalidate(globalLeaderboardProvider)
      ..invalidate(myGlobalRankProvider)
      // The profile row carries `total_points_lifetime` itself.
      ..invalidate(profileControllerProvider);
    if (groupId == null) return;
    ref
      ..invalidate(groupBidsProvider(groupId))
      ..invalidate(groupLeaderboardProvider(groupId))
      ..invalidate(groupDayProvider(groupId))
      ..invalidate(weekSummaryProvider(groupId))
      ..invalidate(groupsTodayProvider)
      ..invalidate(groupProvider(groupId));
    if (includeWird) ref.invalidate(todayWirdProvider(groupId));
  }

  /// After the member's own name or photo changed.
  ///
  /// The Profile card is not the only place the member is drawn: the Today
  /// header, every group's members list, both rankings, the log, the bidders,
  /// the group admin's roster and reports, and the app-admin user list all hold
  /// their own copy of the name and picture, read from the server. One edit has
  /// to reach all of them at once — never a restart.
  static void afterIdentity(Ref ref, String userId) {
    ref
      ..invalidate(profileProvider(userId))
      ..invalidate(groupDayProvider)
      ..invalidate(groupLeaderboardProvider)
      ..invalidate(groupLogProvider)
      ..invalidate(groupBidsProvider)
      ..invalidate(groupsTodayProvider)
      ..invalidate(globalLeaderboardProvider)
      ..invalidate(myGlobalRankProvider)
      ..invalidate(khatmahsProvider)
      ..invalidate(myNotificationsProvider)
      // The group admins' own surfaces: the roster, the join-request rows (they
      // carry the requester's name and photo) and the reports (reporter and
      // reported).
      ..invalidate(adminMembersProvider)
      ..invalidate(adminJoinRequestsProvider)
      ..invalidate(adminReportsProvider)
      // The app-admin user list, which names members too.
      ..invalidate(appAdminUsersProvider);
  }

  /// After a group's own row changed: its name, picture, colour, page count,
  /// invite code, feature switches, khatmah round or membership.
  ///
  /// `myGroupsProvider` holds the full group row and is what Today, the Groups
  /// tab, the group pill and `currentGroupProvider` read, so leaving it out is
  /// what made a renamed group show its old name until a restart.
  static void afterGroup(Ref ref, String groupId) {
    ref
      ..invalidate(myGroupsProvider)
      ..invalidate(groupProvider(groupId))
      ..invalidate(publicGroupsProvider)
      ..invalidate(groupsTodayProvider)
      ..invalidate(groupDayProvider(groupId))
      ..invalidate(groupLeaderboardProvider(groupId))
      ..invalidate(todayWirdProvider(groupId))
      ..invalidate(weekSummaryProvider(groupId))
      ..invalidate(khatmahsProvider(groupId))
      ..invalidate(groupLogProvider(groupId))
      ..invalidate(adminOverviewProvider(groupId))
      ..invalidate(adminMembersProvider(groupId))
      ..invalidate(appAdminGroupsProvider)
      ..invalidate(appAdminGroupMembersProvider(groupId));
  }

  /// After the caller joined, created, left or deleted a group.
  static void afterMembership(Ref ref, {String? groupId}) {
    ref
      ..invalidate(myGroupsProvider)
      ..invalidate(myJoinRequestsProvider)
      ..invalidate(publicGroupsProvider)
      ..invalidate(groupsTodayProvider);
    if (groupId != null) afterGroup(ref, groupId);
  }

  /// After an app-admin decision: a ban, an unban, a member-limit grant, a
  /// review of a limit request, a broadcast or a group deletion.
  ///
  /// The dashboard reads one `admin_stats` row plus the paged lists, so both
  /// have to be re-read — the counters move on the server, never on the phone.
  static void afterAdminDecision(Ref ref, {String? groupId}) {
    ref
      ..invalidate(appAdminStatsProvider)
      ..invalidate(appAdminPendingCountProvider)
      ..invalidate(appAdminGroupsProvider)
      ..invalidate(appAdminUsersProvider)
      ..invalidate(appAdminRequestsProvider);
    if (groupId != null) {
      ref
        ..invalidate(appAdminGroupMembersProvider(groupId))
        ..invalidate(groupProvider(groupId))
        ..invalidate(myGroupsProvider);
    }
  }

  /// After the member's notification preferences changed.
  static void afterNotificationPrefs(Ref ref) =>
      ref.invalidate(notificationPrefsProvider);

  /// Signs out: drops the whole server-backed cache, so the next account can
  /// never be shown the previous one's data.
  ///
  /// The account-scoped lists are deliberately gated on `accountUserProvider`
  /// *and* invalidated here: the first makes a signed-out app read nothing, the
  /// second makes sure a signed-in one re-reads instead of trusting a row that
  /// survived the sign-out.
  static void afterSignOut(Ref ref) {
    ref
      ..invalidate(myGroupsProvider)
      ..invalidate(groupsTodayProvider)
      ..invalidate(myTotalsProvider)
      ..invalidate(myStatsProvider)
      ..invalidate(myFreezeProvider)
      ..invalidate(myNotificationsProvider)
      ..invalidate(unreadNotificationsProvider)
      ..invalidate(popupAnnouncementsProvider)
      ..invalidate(globalLeaderboardProvider)
      ..invalidate(myGlobalRankProvider)
      ..invalidate(completedKhatmahsProvider)
      ..invalidate(appAdminStatsProvider)
      ..invalidate(appAdminUsersProvider)
      ..invalidate(appAdminGroupsProvider);
  }
}
