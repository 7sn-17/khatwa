import 'dart:convert';

import 'package:khatwa/data/models/admin_report.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// The reports-and-penalties queue's one door to Supabase.
///
/// Thin by design: every method is one RPC and nothing else, because the server
/// owns the whole contract — who may read a group's queue, who may act on whom,
/// the required reason, the effects a penalty applies and the trail it leaves.
/// This class never decides permission; it carries the server's answer or its
/// named refusal.
class ReportsRepository {
  /// The queue. [groupId] **must** be named by a group admin; an app admin may
  /// pass null to read every group's.
  ///
  /// [status] filters on the report's own state; null asks for all of them.
  Future<List<AdminReport>> fetchReports({
    String? groupId,
    String? status = 'open',
  }) async => _rows(
    await _rpc('admin_report_list', <String, Object?>{
      'p_group': groupId,
      'p_status': status,
    }),
  );

  /// Settles a report: `reviewed` / `actioned` / `dismissed`, with the admin's
  /// own words. Applying a penalty is a separate call.
  Future<AdminReport> resolveReport({
    required String reportId,
    required String status,
    String? resolution,
  }) async => AdminReport.fromJson(
    _one(
      await _rpc('admin_report_resolve', <String, Object?>{
        'p_report': reportId,
        'p_status': status,
        'p_resolution': resolution,
      }),
    ),
  );

  /// Records a penalty **and applies it** in the same transaction.
  Future<AdminPenalty> applyPenalty({
    required String scope,
    required String userId,
    required String type,
    required String reason,
    String? groupId,
    Map<String, Object?>? params,
    DateTime? endsAt,
    String? reportId,
  }) async => AdminPenalty.fromJson(
    _one(
      await _rpc('admin_penalty_apply', <String, Object?>{
        'p_scope': scope,
        'p_group': scope == 'group' ? groupId : null,
        'p_user': userId,
        'p_type': type,
        'p_reason': reason,
        'p_params': params ?? const <String, Object?>{},
        'p_ends_at': endsAt?.toUtc().toIso8601String(),
        'p_report_id': reportId,
      }),
    ),
  );

  /// The penalties list. [groupId] is required of a group admin; [activeOnly]
  /// narrows to what is still in force.
  Future<List<AdminPenalty>> fetchPenalties({
    String? groupId,
    String? userId,
    bool? activeOnly,
  }) async => _penaltyRows(
    await _rpc('admin_penalty_list', <String, Object?>{
      'p_group': groupId,
      'p_user': userId,
      'p_active': activeOnly,
    }),
  );

  /// Lifts a penalty. A reason is required, and the row keeps both the decision
  /// and the lift.
  Future<AdminPenalty> liftPenalty({
    required String penaltyId,
    required String reason,
  }) async => AdminPenalty.fromJson(
    _one(
      await _rpc('admin_penalty_lift', <String, Object?>{
        'p_penalty': penaltyId,
        'p_reason': reason,
      }),
    ),
  );

  /// Files a report about someone the caller shares **no group** with — the
  /// general leaderboard's road. The row is written with `group_id = NULL`,
  /// which is what confines it to the app admin: a group admin can never be
  /// shown it.
  ///
  /// Refused by the server with `use_group_report` when the two do share a
  /// group (that is `group_repository.reportMember`'s job), and
  /// `already_reported_today` for a second report on the same person that day,
  /// whichever road filed the first.
  Future<AdminReport> reportUser({
    required String userId,
    required String reason,
    String? details,
  }) async => AdminReport.fromJson(
    _one(
      await _rpc('report_user', <String, Object?>{
        'p_reported': userId,
        'p_reason': reason,
        'p_details': details,
      }),
    ),
  );

  Future<Object?> _rpc(String function, Map<String, Object?> params) =>
      SupabaseService.client.rpc(function, params: params);

  static List<AdminReport> _rows(Object? data) => <AdminReport>[
    for (final row in _list(data)) AdminReport.fromJson(row),
  ];

  static List<AdminPenalty> _penaltyRows(Object? data) => <AdminPenalty>[
    for (final row in _list(data)) AdminPenalty.fromJson(row),
  ];

  /// PostgREST hands a `setof` back as a list; the string branch keeps an older
  /// gateway honest.
  static List<Map<String, Object?>> _list(Object? data) {
    final rows = switch (data) {
      final List<dynamic> list => list,
      final String raw => jsonDecode(raw) as List<dynamic>,
      _ => const <dynamic>[],
    };
    return <Map<String, Object?>>[
      for (final row in rows)
        if (row is Map<String, Object?>) row,
    ];
  }

  /// A single row.
  static Map<String, Object?> _one(Object? data) {
    final map = switch (data) {
      final Map<String, Object?> row => row,
      final String raw => jsonDecode(raw) as Map<String, Object?>,
      _ => throw StateError('reports_empty_row'),
    };
    return map;
  }
}
