import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/data/models/group.dart';
import 'package:khatwa/data/models/group_member_view.dart';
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
      'id, name, type, invite_code, pages_per_day, current_group_page, '
      'admin_id, status';
  static const _memberColumns =
      'user_id, role, joined_at, profiles(display_name, avatar_url)';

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

  /// The members of a group (admin first), with names and pictures.
  Future<List<GroupMemberView>> fetchMembers(String groupId) async {
    final rows = await SupabaseService.client
        .from('group_members')
        .select(_memberColumns)
        .eq('group_id', groupId)
        .order('role')
        .order('joined_at');
    return [
      for (final row in rows)
        GroupMemberView(
          userId: row['user_id'] as String,
          displayName:
              (row['profiles'] as Map<String, dynamic>?)?['display_name']
                  as String? ??
              '',
          avatarUrl:
              (row['profiles'] as Map<String, dynamic>?)?['avatar_url']
                  as String?,
          isAdmin: row['role'] == 'admin',
        ),
    ];
  }

  /// Creates a private group with the caller as admin.
  Future<Group> createGroup({
    required String name,
    required int pagesPerDay,
  }) async {
    final data = await _rpc('create_group', {
      'p_name': name,
      'p_pages_per_day': pagesPerDay,
    });
    return _asGroup(data);
  }

  /// Joins an active group by its 6-digit code.
  Future<Group> joinByCode(String code) async {
    final data = await _rpc('join_group_by_code', {'p_code': code});
    return _asGroup(data);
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

  /// Hands admin to another member.
  Future<void> transferAdmin(String groupId, String newAdminId) async {
    await _rpc('transfer_admin', {
      'p_group': groupId,
      'p_new_admin': newAdminId,
    });
  }

  /// Ends a group permanently (no pause — PRD §6.5).
  Future<void> endGroup(String groupId) async {
    await _rpc('end_group', {'p_group': groupId});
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

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw GroupException(_mapError(error.message));
    }
  }

  static Group _asGroup(Object? data) {
    final row = data is List ? data.first : data;
    return Group.fromJson(row! as Map<String, dynamic>);
  }

  static GroupError _mapError(String message) {
    if (message.contains('too_many_admin_groups')) {
      return GroupError.tooManyAdminGroups;
    }
    if (message.contains('too_many_groups')) return GroupError.tooManyGroups;
    if (message.contains('group_full')) return GroupError.groupFull;
    if (message.contains('invalid_code')) return GroupError.invalidCode;
    if (message.contains('invalid_name')) return GroupError.invalidName;
    if (message.contains('invalid_pages')) return GroupError.invalidPages;
    if (message.contains('not_admin')) return GroupError.notAdmin;
    if (message.contains('not_member')) return GroupError.notMember;
    return GroupError.unknown;
  }
}
