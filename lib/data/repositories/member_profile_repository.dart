import 'dart:convert';

import 'package:khatwa/data/models/member_profile_summary.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// The one read behind every member sheet.
///
/// Deliberately a single method: the server owns the whole contract — who may
/// be seen, what a group's scope adds, and what is never sent — and this class
/// only carries the answer. It never decides permission.
class MemberProfileRepository {
  /// The member's profile, scoped to [groupId] when one is named.
  ///
  /// A named group the caller is not in is refused by the server with
  /// `forbidden`; this method does not pre-check it, because a hidden control
  /// is not a guard.
  Future<MemberProfileSummary> fetch({
    required String userId,
    String? groupId,
  }) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'member_profile_summary',
      params: <String, Object?>{'p_group_id': groupId, 'p_user_id': userId},
    );
    final map = switch (data) {
      final Map<String, Object?> row => row,
      final String raw => jsonDecode(raw) as Map<String, Object?>,
      _ => throw StateError('member_profile_empty'),
    };
    return MemberProfileSummary.fromJson(map);
  }
}
