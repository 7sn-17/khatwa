import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/data/models/admin_dashboard.dart';
import 'package:khatwa/data/models/admin_limit_request.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The platform app admin's surface (`profiles.is_app_admin`).
///
/// One repository for the dashboard, deliberately thin: every method is one RPC
/// and nothing else. The server refuses each of them for a caller who is not
/// the app admin, so this class never decides permission — it only carries the
/// answer.
///
/// Cost shape (spec §12): sections read on demand, lists page, and every write
/// is a single call that returns the new state so the screen can update in
/// place without a reload.
class AppAdminRepository {
  /// Whether the signed-in user is the platform app admin.
  Future<bool> isAppAdmin() async {
    final data = await SupabaseService.client.rpc<Object?>('my_app_admin');
    return data == true;
  }

  /// The four headline numbers: one row, no scan.
  Future<AdminStats?> fetchStats() async {
    final data = await _rpc('admin_stats_get', const <String, Object?>{});
    if (data is! List<dynamic> || data.isEmpty) return null;
    return AdminStats.fromJson(data.first as Map<String, Object?>);
  }

  /// One page of groups, filtered by [search] on the server.
  Future<List<AdminGroupRow>> fetchGroups({
    String? search,
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await _rpc('admin_groups_list', <String, Object?>{
      'p_search': (search == null || search.trim().isEmpty) ? null : search,
      'p_limit': limit,
      'p_offset': offset,
    });
    if (data is! List<dynamic>) return const <AdminGroupRow>[];
    return <AdminGroupRow>[
      for (final row in data)
        AdminGroupRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// One group's roster, read only when the admin opens the group.
  Future<List<AdminGroupMemberRow>> fetchGroupMembers(String groupId) async {
    final data = await _rpc('admin_group_members', <String, Object?>{
      'p_group': groupId,
    });
    if (data is! List<dynamic>) return const <AdminGroupMemberRow>[];
    return <AdminGroupMemberRow>[
      for (final row in data)
        AdminGroupMemberRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Sets a group's member ceiling directly, returning the settled numbers.
  Future<({int memberCount, int maxMembers})> setGroupLimit({
    required String groupId,
    required int limit,
  }) async {
    final data = await _rpc('admin_set_group_limit', <String, Object?>{
      'p_group': groupId,
      'p_limit': limit,
    });
    if (data is! List<dynamic> || data.isEmpty) {
      throw const GroupException(GroupError.unknown);
    }
    final row = data.first as Map<String, Object?>;
    return (
      memberCount: (row['member_count'] as num?)?.toInt() ?? 0,
      maxMembers: (row['max_members'] as num?)?.toInt() ?? limit,
    );
  }

  /// Deletes a group. Its members are told, and their read pages stay theirs.
  Future<void> deleteGroup(String groupId) async {
    await _rpc('admin_delete_group', <String, Object?>{'p_group': groupId});
  }

  /// One page of users, filtered by [search] (name or email) on the server.
  Future<List<AdminUserRow>> fetchUsers({
    String? search,
    int limit = 20,
    int offset = 0,
  }) async {
    final data = await _rpc('admin_users_list', <String, Object?>{
      'p_search': (search == null || search.trim().isEmpty) ? null : search,
      'p_limit': limit,
      'p_offset': offset,
    });
    if (data is! List<dynamic>) return const <AdminUserRow>[];
    return <AdminUserRow>[
      for (final row in data)
        AdminUserRow.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Assigns or clears a manual gray/blue verification badge for one member.
  ///
  /// Gold is owner-only and is never set here; the server enforces the
  /// app-admin guard, the allowed values and the audit row.
  Future<void> setVerificationBadge(String userId, String badge) async {
    await _rpc('admin_set_verification_badge', <String, Object?>{
      'p_user': userId,
      'p_badge': badge,
    });
  }

  /// Updates one verification badge's copy or the automatic-blue switch.
  ///
  /// The server enforces the app-admin guard, the allowed tier, the copy
  /// limits and the audit row, and returns the settled config row.
  Future<VerificationBadgeConfig?> updateVerificationBadgeConfig({
    String? badge,
    String? name,
    String? description,
    bool? autoBlueEnabled,
  }) async {
    final data = await _rpc(
      'admin_update_verification_badge_config',
      <String, Object?>{
        'p_badge': badge,
        'p_name': name,
        'p_description': description,
        'p_auto_blue_enabled': autoBlueEnabled,
      },
    );
    if (data is! List<dynamic> || data.isEmpty) return null;
    final row = data.first;
    if (row is! Map) return null;
    return VerificationBadgeConfig.fromJson(Map<String, Object?>.from(row));
  }

  /// Bans the person and every address they were seen at, as one action.
  Future<void> banPhoneAndIp(String userId, {String? reason}) async {
    await _rpc('admin_ban_phone_ip', <String, Object?>{
      'p_user': userId,
      'p_reason': reason,
    });
  }

  /// Lifts the account ban and the addresses banned with it.
  Future<void> unbanPhoneAndIp(String userId) async {
    await _rpc('admin_unban_phone_ip', <String, Object?>{'p_user': userId});
  }

  /// Sends one warning to one user: the admin's own words, and nothing else.
  Future<void> warnUser(String userId, String body) async {
    await _rpc('admin_warn_user', <String, Object?>{
      'p_member': userId,
      'p_body': body,
    });
  }

  /// Deletes one account, permanently.
  ///
  /// The data removal is the `admin_delete_account` RPC (its own `forbidden`
  /// guard); the auth user is removed by the `delete-account` Edge Function,
  /// which is the only holder of the service role. The function refuses a
  /// non-admin, the admin themselves and another app admin, so this method
  /// carries the answer rather than deciding anything.
  Future<void> deleteUser(String userId) async {
    try {
      final response = await SupabaseService.client.functions.invoke(
        'delete-account',
        body: <String, Object?>{'user_id': userId},
      );
      final data = response.data;
      if (data is Map && data['error'] != null) {
        throw GroupException(_mapError('${data['error']}'));
      }
    } on GroupException {
      rethrow;
    } on Object catch (error) {
      // A non-2xx answer carries the server's own code inside the exception,
      // and a dropped connection carries none — both are read here, so this
      // stays correct whatever the functions client throws.
      throw GroupException(_mapTransportError(error));
    }
  }

  /// The server's code inside a thrown functions error, or `offline` when the
  /// device never reached the server at all.
  static GroupError _mapTransportError(Object error) {
    final text = error.toString();
    final mapped = _mapError(text);
    if (mapped != GroupError.unknown) return mapped;
    if (text.contains('SocketException') ||
        text.contains('TimeoutException') ||
        text.contains('ClientException')) {
      return GroupError.offline;
    }
    return GroupError.unknown;
  }

  /// Sends one message to every existing user, on the chosen channel only.
  Future<void> broadcast({
    required AdminChannel channel,
    required String title,
    required String body,
  }) async {
    await _rpc('admin_broadcast', <String, Object?>{
      'p_channel': channel.wire,
      'p_title': title,
      'p_body': body,
    });
  }

  /// The member-limit queue, oldest first (one small call).
  ///
  /// [status] filters by outcome; [groupId] narrows to one group; [excludeId]
  /// drops one request (a group's history without the card that is already
  /// open, so nothing is filtered on the client).
  Future<List<AdminLimitRequest>> fetchLimitRequests({
    String? status = 'pending',
    String? groupId,
    String? excludeId,
  }) async {
    final data = await _rpc('admin_member_limit_requests', <String, Object?>{
      'p_status': status,
      'p_group': groupId,
      'p_exclude': excludeId,
    });
    if (data is! List<dynamic>) return const <AdminLimitRequest>[];
    return <AdminLimitRequest>[
      for (final row in data)
        AdminLimitRequest.fromJson(row as Map<String, Object?>),
    ];
  }

  /// Answers a request. [finalLimit] is the exact cap to grant (it may differ
  /// from what was asked) and is required when approving; [message] is the one
  /// short note — optional on an approval, required on a rejection, where it is
  /// the reason the group's admins read.
  Future<void> reviewLimitRequest({
    required String requestId,
    required String status,
    int? finalLimit,
    String? message,
  }) async {
    await _rpc('review_member_limit_request', <String, Object?>{
      'p_request': requestId,
      'p_status': status,
      'p_final_limit': finalLimit,
      'p_message': message,
    });
  }

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw GroupException(_mapError(error.message));
    }
  }

  /// The server's own error codes, in the order they are worth checking.
  static const List<(String, GroupError)> _codes = <(String, GroupError)>[
    // The guard every app-admin RPC raises (SQLSTATE 42501).
    ('forbidden', GroupError.notAppAdmin),
    ('limit_below_members', GroupError.limitBelowMembers),
    ('invalid_limit', GroupError.invalidLimit),
    ('group_not_found', GroupError.groupNotFound),
    ('user_not_found', GroupError.userNotFound),
    ('cannot_ban_self', GroupError.cannotBanSelf),
    ('cannot_ban_app_admin', GroupError.cannotBanAppAdmin),
    ('cannot_warn_self', GroupError.cannotWarnSelf),
    ('cannot_warn_app_admin', GroupError.cannotWarnAppAdmin),
    ('cannot_delete_self', GroupError.cannotDeleteSelf),
    ('cannot_delete_app_admin', GroupError.cannotDeleteAppAdmin),
    ('invalid_channel', GroupError.invalidChannel),
    ('title_required', GroupError.titleRequired),
    ('title_too_long', GroupError.textTooLong),
    ('body_required', GroupError.bodyRequired),
    ('body_too_long', GroupError.bodyTooLong),
    ('message_too_long', GroupError.messageTooLong),
    ('reason_required', GroupError.reasonRequired),
    ('request_not_found', GroupError.requestNotFound),
    ('request_not_pending', GroupError.requestNotPending),
  ];

  static GroupError _mapError(String message) {
    for (final (needle, error) in _codes) {
      if (message.contains(needle)) return error;
    }
    return GroupError.unknown;
  }
}
