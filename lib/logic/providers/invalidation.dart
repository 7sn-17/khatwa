import 'package:khatwa/logic/providers/admin_provider.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/member_profile_provider.dart';
import 'package:khatwa/logic/providers/notification_prefs_provider.dart';
import 'package:khatwa/logic/providers/notifications_provider.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:khatwa/logic/providers/ranking_provider.dart';
import 'package:khatwa/logic/providers/wird_provider.dart';

/// The `invalidate` of a `Ref` **or** a `WidgetRef`, taken as the tear-off
/// `ref.invalidate` — the one call shape the two share.
///
/// Deliberately `dynamic`: the parameter type both `invalidate` methods take
/// (`ProviderOrFamily`) is not exported by the public riverpod libraries, so
/// there is no name to write a shared signature with, and a helper typed on
/// `Ref` cannot accept a screen's `WidgetRef` at all. Everything below calls
/// it exactly the way both refs do.
///
typedef Invalidate = dynamic;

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
/// A **family** is invalidated bare (`invalidate(groupBidsProvider)`), which
/// drops every parameter it holds; that is what a name change needs, since the
/// member is drawn in *every* group's rows.
///
/// The import graph is deliberately circular (this file names the providers and
/// the controllers call these helpers). Dart resolves that at compile time and
/// there is no load-time cycle: nothing here is initialised at the top level.
abstract final class KhatwaInvalidation {
  /// Calls the caller's `invalidate` tear-off, which is dynamic for the reason
  /// set out above the typedef. One adapter keeps the rest of the file ordinary
  /// typed code, and both refs accept exactly the one provider argument below.
  static void _inv(Invalidate invalidate, Object provider) {
    // `Ref` and `WidgetRef` share no exported parameter type for `invalidate`,
    // so this one call has to be dynamic by necessity.
    // ignore: avoid_dynamic_calls
    invalidate(provider);
  }

  /// After anything that changes the member's own points, pages or streak.
  ///
  /// [groupId] adds the per-group surfaces: the bidders row, the group's
  /// ranking, the day view's streaks, the week strip, today's wird and the
  /// shell's «أنهوا» counters. Pass `includeWird: false` from inside
  /// `TodayWird` itself, which has just put the server's own row into its state
  /// and does not need a refetch of what it is holding.
  static void afterPoints(
    Invalidate invalidate, {
    String? groupId,
    bool includeWird = true,
  }) {
    _inv(invalidate, myTotalsProvider);
    _inv(invalidate, myStatsProvider);
    _inv(invalidate, myAdhkarStatsProvider);
    _inv(invalidate, myFreezeProvider);
    _inv(invalidate, completedKhatmahsProvider);
    // Both app-wide boards, and the member's own line on them — placement is by
    // period points, so a single wird moves them.
    _inv(invalidate, globalLeaderboardProvider);
    _inv(invalidate, myGlobalRankProvider);
    _inv(invalidate, rankingBoardProvider);
    _inv(invalidate, badgeStatsProvider);
    _inv(invalidate, pointsSourcesProvider);
    _inv(invalidate, pointsSourcesTodayProvider);
    _inv(invalidate, badgeCelebrationsProvider);
    _inv(invalidate, memberProfileProvider);
    // **Not** the profile row. It carries no counter of its own —
    // `total_points_lifetime` is never written, and every total is summed from
    // `points_ledger` by `my_totals` — so re-reading it here was one wasted
    // select (and two launch-cache writes) on every finish.
    if (groupId == null) return;
    _inv(invalidate, groupBidsProvider(groupId));
    _inv(invalidate, groupLeaderboardProvider);
    _inv(invalidate, groupDayProvider(groupId));
    _inv(invalidate, weekSummaryProvider(groupId));
    _inv(invalidate, groupsTodayProvider);
    _inv(invalidate, groupProvider(groupId));
    if (includeWird) _inv(invalidate, todayWirdProvider(groupId));
  }

  /// After reconnecting / syncing offline actions: every dynamic surface is
  /// re-read so stale offline numbers never stay on screen.
  static void afterReconnect(Invalidate invalidate) {
    _inv(invalidate, myTotalsProvider);
    _inv(invalidate, myStatsProvider);
    _inv(invalidate, myAdhkarStatsProvider);
    _inv(invalidate, myFreezeProvider);
    _inv(invalidate, completedKhatmahsProvider);
    _inv(invalidate, globalLeaderboardProvider);
    _inv(invalidate, myGlobalRankProvider);
    _inv(invalidate, rankingBoardProvider);
    _inv(invalidate, badgeStatsProvider);
    _inv(invalidate, pointsSourcesProvider);
    _inv(invalidate, pointsSourcesTodayProvider);
    _inv(invalidate, badgeCelebrationsProvider);
    _inv(invalidate, memberProfileProvider);
    _inv(invalidate, myGroupsProvider);
    _inv(invalidate, groupsTodayProvider);
    _inv(invalidate, groupBidsProvider);
    _inv(invalidate, groupDayProvider);
    _inv(invalidate, weekSummaryProvider);
    _inv(invalidate, todayWirdProvider);
    _inv(invalidate, groupLeaderboardProvider);
    _inv(invalidate, groupProvider);
    _inv(invalidate, unreadNotificationsProvider);
    _inv(invalidate, myNotificationsProvider);
  }

  /// After the member's own name or photo changed.
  ///
  /// The Profile card is not the only place the member is drawn: the Today
  /// header, every group's members list, both rankings, the log, the bidders,
  /// the group admin's roster and reports, and the app-admin user list all hold
  /// their own copy of the name and picture, read from the server. One edit has
  /// to reach all of them at once — never a restart.
  static void afterIdentity(Invalidate invalidate, String userId) {
    _inv(invalidate, profileProvider(userId));
    _inv(invalidate, groupDayProvider);
    _inv(invalidate, groupLeaderboardProvider);
    _inv(invalidate, groupLogProvider);
    _inv(invalidate, groupBidsProvider);
    _inv(invalidate, groupsTodayProvider);
    _inv(invalidate, globalLeaderboardProvider);
    _inv(invalidate, myGlobalRankProvider);
    _inv(invalidate, rankingBoardProvider);
    _inv(invalidate, memberProfileProvider);
    _inv(invalidate, khatmahsProvider);
    _inv(invalidate, myNotificationsProvider);
    // The group admins' own surfaces: the roster and the join-request rows
    // (they carry the requester's name and photo).
    _inv(invalidate, adminMembersProvider);
    _inv(invalidate, adminJoinRequestsProvider);
    // The app-admin user list, which names members too.
    _inv(invalidate, appAdminUsersProvider);
  }

  /// After a group's own row changed: its name, picture, colour, page count,
  /// invite code, feature switches, khatmah round or membership.
  ///
  /// `myGroupsProvider` holds the full group row and is what Today, the Groups
  /// tab, the group pill and `currentGroupProvider` read, so leaving it out is
  /// what made a renamed group show its old name until a restart. **A provider
  /// cannot invalidate itself**, so when the write happens *inside*
  /// `MyGroups` the caller passes `self: false` and refreshes its own list
  /// with `ref.invalidateSelf()` instead; every other caller (a screen's
  /// `WidgetRef`) keeps the default.
  static void afterGroup(
    Invalidate invalidate,
    String groupId, {
    bool self = true,
  }) {
    if (self) _inv(invalidate, myGroupsProvider);
    _inv(invalidate, groupProvider(groupId));
    _inv(invalidate, publicGroupsProvider);
    _inv(invalidate, groupsTodayProvider);
    _inv(invalidate, groupDayProvider(groupId));
    _inv(invalidate, groupLeaderboardProvider);
    _inv(invalidate, todayWirdProvider(groupId));
    _inv(invalidate, weekSummaryProvider(groupId));
    _inv(invalidate, khatmahsProvider(groupId));
    _inv(invalidate, groupLogProvider(groupId));
    _inv(invalidate, adminOverviewProvider(groupId));
    _inv(invalidate, adminMembersProvider(groupId));
    _inv(invalidate, appAdminGroupsProvider);
    _inv(invalidate, appAdminGroupMembersProvider(groupId));
  }

  /// After the caller joined, created, left or deleted a group.
  ///
  /// Like [afterGroup], `myGroupsProvider` is refreshed by the caller itself
  /// (`self: false` + `ref.invalidateSelf()`) when the mutation ran inside
  /// `MyGroups`, because a provider cannot invalidate itself.
  static void afterMembership(
    Invalidate invalidate, {
    String? groupId,
    bool self = true,
  }) {
    if (self) _inv(invalidate, myGroupsProvider);
    _inv(invalidate, myJoinRequestsProvider);
    _inv(invalidate, publicGroupsProvider);
    _inv(invalidate, groupsTodayProvider);
    if (groupId != null) afterGroup(invalidate, groupId, self: self);
  }

  /// After an app-admin decision: a ban, an unban, a member-limit grant, a
  /// review of a limit request, a broadcast or a group deletion.
  ///
  /// The dashboard reads one `admin_stats` row plus the paged lists, so both
  /// have to be re-read — the counters move on the server, never on the phone.
  static void afterAdminDecision(Invalidate invalidate, {String? groupId}) {
    _inv(invalidate, appAdminStatsProvider);
    _inv(invalidate, appAdminPendingCountProvider);
    _inv(invalidate, appAdminGroupsProvider);
    _inv(invalidate, appAdminUsersProvider);
    _inv(invalidate, appAdminRequestsProvider);
    if (groupId == null) return;
    _inv(invalidate, appAdminGroupMembersProvider(groupId));
    _inv(invalidate, groupProvider(groupId));
    _inv(invalidate, myGroupsProvider);
  }

  /// After the member's notification preferences changed.
  static void afterNotificationPrefs(Invalidate invalidate) =>
      _inv(invalidate, notificationPrefsProvider);

  /// Signs out: drops the whole server-backed cache, so the next account can
  /// never be shown the previous one's data.
  static void afterSignOut(Invalidate invalidate) {
    _inv(invalidate, myGroupsProvider);
    _inv(invalidate, groupsTodayProvider);
    _inv(invalidate, myTotalsProvider);
    _inv(invalidate, myStatsProvider);
    _inv(invalidate, myAdhkarStatsProvider);
    _inv(invalidate, myFreezeProvider);
    _inv(invalidate, myNotificationsProvider);
    _inv(invalidate, unreadNotificationsProvider);
    _inv(invalidate, popupAnnouncementsProvider);
    _inv(invalidate, globalLeaderboardProvider);
    _inv(invalidate, myGlobalRankProvider);
    _inv(invalidate, rankingBoardProvider);
    _inv(invalidate, badgeStatsProvider);
    _inv(invalidate, pointsSourcesProvider);
    _inv(invalidate, pointsSourcesTodayProvider);
    _inv(invalidate, badgeCelebrationsProvider);
    _inv(invalidate, memberProfileProvider);
    _inv(invalidate, completedKhatmahsProvider);
    _inv(invalidate, appAdminStatsProvider);
    _inv(invalidate, appAdminUsersProvider);
    _inv(invalidate, appAdminGroupsProvider);
  }
}
