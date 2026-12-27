import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/data/models/admin_member.dart';
import 'package:khatwa/data/models/admin_overview.dart';
import 'package:khatwa/data/models/admin_requests.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_event.dart';
import 'package:khatwa/data/models/group_member_day.dart';
import 'package:khatwa/data/models/group_today_counts.dart';
import 'package:khatwa/data/models/group_wird_effect.dart';
import 'package:khatwa/data/models/join_result.dart';
import 'package:khatwa/data/models/khatmah.dart';
import 'package:khatwa/data/models/leaderboard_row.dart';
import 'package:khatwa/data/models/member_limit_request.dart';
import 'package:khatwa/data/models/pending_join_request.dart';
import 'package:khatwa/data/models/public_group.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reads/writes groups through RLS and the Phase 1.2 RPCs (PRD §6).
///
/// Writes always go through `SECURITY DEFINER` functions so limits and the
/// invite code are enforced server-side; the tables themselves have no insert
/// policy.
class GroupRepository {
  // Explicit columns only — no `SELECT *` (PRD §3.2).
  static const _groupColumns =
      'id, name, type, invite_code, join_policy, pages_per_day, '
      'current_group_page, admin_id, status, group_streak, '
      'khatmah_number, khatmah_started_at, '
      'encourage_on, bidding_on, freeze_on, ranking_on, '
      'icon_name, cover, picture_url, member_count';

  /// The signed-in user's active groups.
  Future<List<Group>> fetchMyGroups() async {
    final rows = await SupabaseService.client
        .from('groups')
        .select(_groupColumns)
        .eq('status', 'active')
        .order('created_at', ascending: false);
    return rows.map(Group.fromJson).toList();
  }

  /// A single group by id, or null if it is not visible to the caller.
  Future<Group?> fetchGroup(String groupId) async {
    final row = await SupabaseService.client
        .from('groups')
        .select(_groupColumns)
        .eq('id', groupId)
        .maybeSingle();
    return row == null ? null : Group.fromJson(row);
  }

  /// The public groups anyone may discover (PRD §6.2).
  ///
  /// One small paged call for the whole list — never one call per card: the
  /// member count, `is_member` and `is_full` all ride along on each row, and
  /// the invite code is never returned.
  Future<List<PublicGroup>> fetchPublicGroups({int limit = 30}) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'public_groups_list',
      params: <String, Object?>{'p_limit': limit},
    );
    if (data is! List<dynamic>) return const <PublicGroup>[];
    return <PublicGroup>[
      for (final row in data) PublicGroup.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Joins a public group straight from the discovery list (PRD §6.2).
  ///
  /// The server owns every rule — it is full, the caller is banned, the caller
  /// is in too many groups — and throws a `GroupException` when it refuses.
  Future<Group> joinPublicGroup(String groupId) async {
    final data = await _rpc('join_public_group', {'p_group': groupId});
    return _asGroup(data);
  }

  /// The group's members today (admin first): names, pictures, both streak
  /// counts, and who finished (PRD §8.3). Computed server-side so the day and
  /// the streaks are never guessed by the phone.
  Future<List<GroupMemberDay>> fetchDayView(String groupId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'group_day_view',
      params: {'p_group': groupId},
    );
    if (data is! List<dynamic>) return const <GroupMemberDay>[];
    return [
      for (final row in data)
        GroupMemberDay.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Creates a group with the caller as admin. [type] is `private` (the
  /// default) or `public`; for a private group the server starts the policy at
  /// `approval`, and the owner can switch it to `code` with [setJoinPolicy].
  Future<Group> createGroup({
    required String name,
    required int pagesPerDay,
    GroupType type = GroupType.private,
  }) async {
    final data = await _rpc('create_group', {
      'p_name': name,
      'p_pages_per_day': pagesPerDay,
      'p_type': type.name,
    });
    return _asGroup(data);
  }

  /// Changes who may join the group (PRD §6.3): `open`, `approval` or `code`.
  Future<Group> setJoinPolicy(String groupId, JoinPolicy policy) async {
    final data = await _rpc('set_join_policy', {
      'p_group': groupId,
      'p_policy': policy.name,
    });
    return _asGroup(data);
  }

  /// Joins an active group by its 6-digit code.
  ///
  /// The RPC answers with jsonb: a real join, or a **pending request** when the
  /// group needs moderator approval. Both come back as a [JoinByCodeResult];
  /// only a real refusal (bad code, banned, blocked, too many tries) throws.
  Future<JoinByCodeResult> joinByCode(String code) async {
    final data = await _rpc('join_group_by_code', {'p_code': code});
    final map = data is Map ? data : const <String, Object?>{};
    if (map['ok'] == true) {
      return JoinByCodeResult(
        pending: map['pending'] == true,
        groupId: map['group_id'] as String?,
        name: map['name'] as String?,
      );
    }
    final errorCode = '${map['error'] ?? ''}';
    if (errorCode.contains('ahead_of_group')) {
      throw GroupException(
        GroupError.aheadOfGroup,
        userPage: (map['user_page'] as num?)?.toInt(),
        groupPage: (map['group_page'] as num?)?.toInt(),
      );
    }
    throw GroupException(_mapJoinError(errorCode));
  }

  /// Resolves an invite code to the group's name without joining, so the
  /// leave-current-group confirmation can name the target group first.
  Future<String?> previewGroupNameByCode(String code) async {
    final data = await _rpc('group_preview_by_code', {'p_code': code});
    if (data is! Map) return null;
    if (data['ok'] != true) return null;
    return data['name'] as String?;
  }

  /// The caller's own live join requests (`my_join_requests`).
  ///
  /// A private group with the `approval` policy opens one of these when its
  /// code is used, and the caller is not in the group until the moderator
  /// answers. One small read returns a handful of rows — the caller's own —
  /// so a screen can show the waiting state without one read per card.
  Future<List<PendingJoinRequest>> fetchMyJoinRequests() async {
    final data = await _rpc('my_join_requests', const <String, Object?>{});
    if (data is! List<dynamic>) return const <PendingJoinRequest>[];
    return <PendingJoinRequest>[
      for (final row in data)
        PendingJoinRequest.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Withdraws the caller's own live join request.
  ///
  /// The server accepts only the requester (or the group's admin) and only
  /// while the request is still `pending`; anything else is refused.
  Future<void> cancelJoinRequest(String requestId) async {
    await _rpc('cancel_join_request', {'p_request': requestId});
  }

  /// Regenerates the invite code and returns the new one.
  Future<String> regenerateInviteCode(String groupId) async {
    final data = await _rpc('regenerate_invite_code', {'p_group': groupId});
    if (data is String) return data;
    throw const GroupException(GroupError.unknown);
  }

  /// Leaves a group; an admin may name a successor. Defaults to the oldest
  /// member (PRD §6.5).
  Future<void> leaveGroup(String groupId, {String? successor}) async {
    await _rpc('leave_group', {'p_group': groupId, 'p_successor': successor});
  }

  /// The owner appoints a plain member as an admin (PRD §6.5).
  ///
  /// Only the owner may: an admin has no say over who leads. The server is the
  /// guard, so a refusal arrives as a [GroupException] like every other write.
  Future<void> promoteAdmin(String groupId, String memberId) async {
    await _rpc('promote_admin', {'p_group': groupId, 'p_member': memberId});
  }

  /// The owner takes the role back, and the member is a plain member again.
  Future<void> demoteAdmin(String groupId, String memberId) async {
    await _rpc('demote_admin', {'p_group': groupId, 'p_admin': memberId});
  }

  /// Hands the group over: the caller becomes an admin and [memberId] the
  /// owner (PRD §6.5). The server moves both roles in one write, so the group
  /// is never left without an owner.
  Future<void> transferOwnership(String groupId, String memberId) async {
    await _rpc('transfer_ownership', {
      'p_group': groupId,
      'p_member': memberId,
    });
  }

  /// Ends a group permanently (no pause — PRD §6.5).
  Future<void> endGroup(String groupId) async {
    await _rpc('end_group', {'p_group': groupId});
  }

  /// Deletes a group for good (admin only): the row and everything it owns are
  /// removed, so a dead group stops using free-plan storage (PRD §6.5).
  Future<void> deleteGroup(String groupId) async {
    await _rpc('delete_group', {'p_group': groupId});
  }

  /// Changes the daily page count. Today's wird is untouched; the change takes
  /// effect from tomorrow's distribution (PRD §7.2).
  Future<Group> updatePagesPerDay(String groupId, int pagesPerDay) async {
    final data = await _rpc('update_group_pages', {
      'p_group': groupId,
      'p_pages_per_day': pagesPerDay,
    });
    return _asGroup(data);
  }

  /// Encourages a member who has not finished today (PRD §8.4): a kind nudge
  /// that never touches streaks or points. Returns how many nudges the caller
  /// may still send this member today (2, then 1, then 0).
  ///
  /// The server owns the rules — you cannot encourage yourself, a finished
  /// member, a non-member, or the same member more than twice a day — and
  /// answers with a `GroupError` in each case.
  Future<int> nudgeMember(String groupId, String userId) async {
    final data = await _rpc('nudge_member', {
      'p_group': groupId,
      'p_user': userId,
    });
    return data is int ? data : 0;
  }

  /// Today's member and done counts for every group the caller is in, for the
  /// Today screen's groups card.
  ///
  /// One small call for the whole card (`my_groups_today`); the client must
  /// never fetch one `group_day_view` per group (free-plan rule).
  Future<List<GroupTodayCounts>> fetchGroupsToday() async {
    final data = await _rpc('my_groups_today', const <String, Object?>{});
    if (data is! List) return const <GroupTodayCounts>[];
    return <GroupTodayCounts>[
      for (final row in data)
        GroupTodayCounts.fromJson(row as Map<String, dynamic>),
    ];
  }

  /// Flips the group's feature switches (PRD §6.4) — admin only. Passing null
  /// for one leaves it as it is.
  Future<Group> setGroupSettings(
    String groupId, {
    bool? encourage,
    bool? bidding,
    bool? freeze,
    bool? ranking,
  }) async {
    final data = await _rpc('set_group_settings', {
      'p_group': groupId,
      'p_encourage': encourage,
      'p_bidding': bidding,
      'p_freeze': freeze,
      'p_ranking': ranking,
    });
    return _asGroup(data);
  }

  /// The group's finished khatmah rounds, newest first (PRD §9).
  ///
  /// Each round carries its number, its day and its member count. The live
  /// round is not here — it is the group row's `khatmah_number` and page
  /// pointer.
  Future<List<Khatmah>> fetchKhatmahs(String groupId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'group_khatmahs',
      params: <String, Object?>{'p_group': groupId},
    );
    if (data is! List<dynamic>) return const <Khatmah>[];
    return <Khatmah>[
      for (final row in data) Khatmah.fromJson(row as Map<String, Object?>),
    ];
  }

  /// A group's ranking for a period (PRD §8.5) — day by default.
  ///
  /// Members only (the RPC checks it). The server returns every member with
  /// their real place, pages and points, so the screen maps a row and never
  /// computes a score: a ranking the client scored is a ranking two clients can
  /// score differently.
  Future<List<LeaderboardRow>> fetchLeaderboard(
    String groupId, {
    String period = 'day',
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'group_leaderboard',
      params: <String, Object?>{'p_group': groupId, 'p_period': period},
    );
    if (data is! List<dynamic>) return const <LeaderboardRow>[];
    return <LeaderboardRow>[
      for (final row in data)
        LeaderboardRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// The page size a group log read uses: one small call, never a full read.
  static const int logPageSize = 30;

  /// The group's log, newest first (PRD §9).
  ///
  /// Members only — the RPC checks it — and paged by time: pass the oldest
  /// loaded [before] to fetch the next page. At most 50 rows per call, the
  /// server's own ceiling. Each row already carries the actor's and the
  /// subject's names and the Damascus day/clock, so the sheet renders a
  /// sentence without a second request and without reading the device clock.
  Future<List<GroupEvent>> fetchGroupLog(
    String groupId, {
    DateTime? before,
    int? limit,
    String? kind,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'group_log',
      params: <String, Object?>{
        'p_group': groupId,
        'p_before': before?.toUtc().toIso8601String(),
        'p_limit': limit ?? logPageSize,
        'p_kind': kind,
      },
    );
    if (data is! List<dynamic>) return const <GroupEvent>[];
    return <GroupEvent>[
      for (final row in data) GroupEvent.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Starts a new khatmah round from page 1 (admin only, PRD §9).
  ///
  /// The finished round is archived by the server, so the caller only has to
  /// re-read the group and its archive.
  Future<Group> restartKhatmah(String groupId) async {
    final data = await _rpc('restart_khatmah', {'p_group': groupId});
    return _asGroup(data);
  }

  // --- Admin settings (Stage D) ---------------------------------------------

  /// The screen's one read: settings, real counts and the caller's own
  /// member-limit request (one row).
  Future<AdminOverview> fetchAdminOverview(String groupId) async {
    final data = await _rpc('group_admin_overview', {'p_group': groupId});
    final row = data is List ? data.first : data;
    return AdminOverview.fromJson(row! as Map<String, Object?>);
  }

  /// The roster the Members tab renders: role, ban state and streak.
  Future<List<AdminMember>> fetchAdminMembers(String groupId) async {
    final data = await _rpc('group_members_list', {'p_group': groupId});
    if (data is! List<dynamic>) return const <AdminMember>[];
    return <AdminMember>[
      for (final row in data) AdminMember.fromJson(row as Map<String, Object?>),
    ];
  }

  /// One save for the whole admin draft.
  ///
  /// Only the arguments passed are written, so the same call serves the save
  /// bar and a single switch, and the server logs the change once. [policy] is
  /// the wire value (`open`/`approval`/`code`), so the UI maps its own
  /// privacy choice without importing a data type.
  ///
  /// [iconName], [cover] and [pictureUrl] are the group's look; like every
  /// other field, a null leaves the stored value untouched.
  Future<Group> updateGroup({
    required String groupId,
    String? name,
    int? pagesPerDay,
    String? policy,
    int? maxMembers,
    bool? encourage,
    bool? bidding,
    bool? freeze,
    bool? ranking,
    String? iconName,
    int? cover,
    String? pictureUrl,
    int? startPage,
  }) async {
    final params = <String, Object?>{
      'p_group': groupId,
      'p_name': name,
      'p_pages': pagesPerDay,
      'p_join_policy': policy,
      'p_max_members': maxMembers,
      'p_encourage': encourage,
      'p_bidding': bidding,
      'p_freeze': freeze,
      'p_ranking': ranking,
    };
    // The identity columns are sent only when chosen: a missing key must mean
    // "leave unchanged", so an omitted cover keeps the stored one.
    if (iconName != null) params['p_icon_name'] = iconName;
    if (cover != null) params['p_cover'] = cover;
    if (pictureUrl != null) params['p_picture_url'] = pictureUrl;
    // The page today's wird starts from. Sent only when the admin chose it, so
    // an unrelated save cannot move the group's pointer.
    if (startPage != null) params['p_start_page'] = startPage;
    final data = await _rpc('update_group', params);
    return _asGroup(data);
  }

  /// Whether today still had a pending row when the wird settings were saved,
  /// and the page the next wird starts from.
  ///
  /// The server answers this because the screen must not guess: a member who
  /// finished at dawn and one who has not opened the app both exist in the same
  /// group, and only the database knows which day's rows are still open.
  Future<GroupWirdEffect> groupWirdEffect(String groupId) async {
    final data = await _rpc('group_wird_effect', <String, Object?>{
      'p_group': groupId,
    });
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    return GroupWirdEffect.fromJson(
      row is Map<String, dynamic> ? row : const <String, dynamic>{},
    );
  }

  /// Asks the app admin for more than the ten members the admin may set.
  ///
  /// The reason is required server-side; the request is a real row the app
  /// admin reads (and answers) with `admin_member_limit_requests`.
  Future<MemberLimitRequest> requestMemberLimit({
    required String groupId,
    required int limit,
    required String reason,
  }) async {
    final data = await _rpc('request_member_limit', <String, Object?>{
      'p_group': groupId,
      'p_limit': limit,
      'p_reason': reason,
    });
    final row = data is List ? data.first : data;
    return MemberLimitRequest.fromJson(row! as Map<String, Object?>);
  }

  /// Pending join requests (admin only).
  Future<List<JoinRequestEntry>> fetchJoinRequests(String groupId) async {
    final data = await _rpc('group_join_requests', {'p_group': groupId});
    if (data is! List<dynamic>) return const <JoinRequestEntry>[];
    return <JoinRequestEntry>[
      for (final row in data)
        JoinRequestEntry.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Accepts a join request; the server refuses when the group is full.
  Future<void> approveJoinRequest(String requestId) async {
    await _rpc('approve_join_request', {'p_request': requestId});
  }

  /// Declines a join request.
  Future<void> rejectJoinRequest(String requestId) async {
    await _rpc('reject_join_request', {'p_request': requestId});
  }

  /// Files a report against a member. The server records it against the group,
  /// so it reaches that group admin's Supervision tab — reports stay inside
  /// their group, and there is no local list.
  Future<void> reportMember({
    required String groupId,
    required String userId,
    required String category,
    required String reason,
    required String details,
  }) async {
    await _rpc('report_member', <String, Object?>{
      'p_group': groupId,
      'p_reported': userId,
      'p_reason': reason,
      'p_details': details,
      'p_category': category,
    });
  }

  /// Removes a member from the group.
  Future<void> kickMember(String groupId, String userId) async {
    await _rpc('kick_member', {'p_group': groupId, 'p_user': userId});
  }

  /// Warns one member of [groupId] with the text they will read.
  ///
  /// One field only — the body is the warning itself, so there is no hidden
  /// "reason". The server refuses an empty body, refuses to warn the group's
  /// admin, and delivers the text to that one member.
  Future<void> warnMember({
    required String groupId,
    required String userId,
    required String body,
  }) async {
    await _rpc('warn_member', <String, Object?>{
      'p_group': groupId,
      'p_member': userId,
      'p_body': body,
    });
  }

  /// Sends one announcement to every member of [groupId].
  ///
  /// The server caps it at two a day per group and refuses an empty body.
  Future<void> sendGroupAnnouncement({
    required String groupId,
    required String body,
  }) async {
    await _rpc('send_group_announcement', <String, Object?>{
      'p_group': groupId,
      'p_body': body,
    });
  }

  /// Bans a member from the group (they cannot rejoin with the same code).
  Future<void> banMember(String groupId, String userId, String reason) async {
    await _rpc('ban_member', {
      'p_group': groupId,
      'p_user': userId,
      'p_reason': reason,
    });
  }

  /// Lifts a ban.
  Future<void> unbanMember(String groupId, String userId) async {
    await _rpc('unban_member', {'p_group': groupId, 'p_user': userId});
  }

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw _exceptionFromMessage(error.message);
    } on TimeoutException {
      throw const GroupException(GroupError.offline);
    } on SocketException {
      throw const GroupException(GroupError.offline);
    } on http.ClientException {
      // A dropped connection or a truncated response: the device never got an
      // answer, so this is offline, not a server refusal.
      throw const GroupException(GroupError.offline);
    }
  }

  static Group _asGroup(Object? data) {
    final row = data is List ? data.first : data;
    return Group.fromJson(row! as Map<String, dynamic>);
  }

  static GroupException _exceptionFromMessage(String message) {
    if (message.contains('ahead_of_group')) {
      final match = RegExp(r'ahead_of_group:(\d+):(\d+)').firstMatch(message);
      return GroupException(
        GroupError.aheadOfGroup,
        userPage: match == null ? null : int.tryParse(match.group(1)!),
        groupPage: match == null ? null : int.tryParse(match.group(2)!),
      );
    }
    return GroupException(_mapError(message));
  }

  static GroupError _mapError(String message) {
    if (message.contains('ahead_of_group')) return GroupError.aheadOfGroup;
    if (message.contains('too_many_admin_groups')) {
      return GroupError.tooManyAdminGroups;
    }
    if (message.contains('too_many_groups')) return GroupError.tooManyGroups;
    if (message.contains('group_full')) return GroupError.groupFull;
    if (message.contains('invalid_code')) return GroupError.invalidCode;
    if (message.contains('invalid_name')) return GroupError.invalidName;
    if (message.contains('invalid_pages')) return GroupError.invalidPages;
    if (message.contains('invalid_start_page')) {
      return GroupError.invalidStartPage;
    }
    // Before `not_admin`: `target_not_admin` contains it.
    if (message.contains('target_not_admin')) {
      return GroupError.targetNotAdmin;
    }
    if (message.contains('target_already_admin')) {
      return GroupError.targetAlreadyAdmin;
    }
    if (message.contains('cannot_promote_self')) {
      return GroupError.targetAlreadyAdmin;
    }
    if (message.contains('cannot_demote_owner')) {
      return GroupError.cannotDemoteOwner;
    }
    if (message.contains('cannot_remove_admin')) {
      return GroupError.cannotRemoveAdmin;
    }
    if (message.contains('cannot_remove_owner')) {
      return GroupError.cannotRemoveOwner;
    }
    if (message.contains('cannot_transfer_to_self')) {
      return GroupError.transferToSelf;
    }
    if (message.contains('not_owner')) return GroupError.notOwner;
    if (message.contains('not_admin')) return GroupError.notAdmin;
    if (message.contains('not_member')) return GroupError.notMember;
    if (message.contains('banned')) return GroupError.banned;
    if (message.contains('account_suspended')) {
      return GroupError.accountSuspended;
    }
    if (message.contains('account_blocked')) return GroupError.accountBlocked;
    if (message.contains('too_many_attempts')) {
      return GroupError.tooManyAttempts;
    }
    if (message.contains('cannot_nudge_self')) return GroupError.nudgeSelf;
    if (message.contains('recipient_muted')) return GroupError.recipientMuted;
    if (message.contains('already_nudged_today')) {
      return GroupError.alreadyNudgedToday;
    }
    if (message.contains('recipient_daily_limit')) {
      return GroupError.recipientDailyLimit;
    }
    if (message.contains('already_finished')) return GroupError.alreadyFinished;
    if (message.contains('not_a_member')) return GroupError.notMember;
    if (message.contains('bidding_off')) return GroupError.biddingOff;
    if (message.contains('freeze_off')) return GroupError.freezeOff;
    if (message.contains('encourage_off')) return GroupError.encourageOff;
    if (message.contains('limit_requires_request')) {
      return GroupError.limitRequiresRequest;
    }
    if (message.contains('reason_required')) {
      return GroupError.reasonRequired;
    }
    if (message.contains('request_pending')) {
      return GroupError.requestPending;
    }
    if (message.contains('invalid_limit')) return GroupError.invalidLimit;
    // `forbidden` is the guard every admin-only RPC raises (Stage D hardening).
    // On the group side it means "you are not this group's admin".
    if (message.contains('forbidden')) return GroupError.notAdmin;
    if (message.contains('body_required')) return GroupError.bodyRequired;
    if (message.contains('body_too_long')) return GroupError.bodyTooLong;
    if (message.contains('cannot_warn_self')) return GroupError.cannotWarnSelf;
    if (message.contains('cannot_warn_owner')) {
      return GroupError.cannotWarnOwner;
    }
    if (message.contains('warning_target_missing')) {
      return GroupError.warningTargetMissing;
    }
    if (message.contains('announcement_limit')) {
      return GroupError.announcementLimit;
    }
    if (message.contains('khatmah_not_finished')) {
      return GroupError.khatmahNotFinished;
    }
    return GroupError.unknown;
  }

  /// The join-code RPC answers with an error *code* string, not a Postgres
  /// message, so it gets its own mapping.
  static GroupError _mapJoinError(String code) {
    if (code.contains('ahead_of_group')) return GroupError.aheadOfGroup;
    if (code.contains('too_many_attempts')) return GroupError.tooManyAttempts;
    if (code.contains('account_suspended')) {
      return GroupError.accountSuspended;
    }
    if (code.contains('account_blocked')) return GroupError.accountBlocked;
    if (code.contains('banned')) return GroupError.banned;
    return _mapError(code);
  }
}
