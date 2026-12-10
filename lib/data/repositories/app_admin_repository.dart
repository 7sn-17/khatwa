import 'package:khatwa/core/errors/group_exception.dart';
import 'package:khatwa/data/models/admin_limit_request.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The platform app admin's surface (`profiles.is_app_admin`).
///
/// Deliberately narrow: a **member-limit request is the only thing that reaches
/// the app admin from a group**. Reports stay inside their group and there is
/// no support inbox, so this repository reads one small queue and writes one
/// decision per answer — no Realtime, no polling, nothing else.
///
/// The flag itself is a server fact ([isAppAdmin] → `my_app_admin`), never
/// local state: the entry point is drawn only when the server says so.
class AppAdminRepository {
  /// Whether the signed-in user is the platform app admin.
  Future<bool> isAppAdmin() async {
    final data = await SupabaseService.client.rpc<Object?>('my_app_admin');
    return data == true;
  }

  /// The member-limit queue, oldest first (one small call).
  ///
  /// [status] filters by outcome; [groupId] narrows to one group; [excludeId]
  /// drops one request (the panel asks for a group's history without the card
  /// that is already open, so nothing is filtered on the client).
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
    ('invalid_limit', GroupError.invalidLimit),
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
