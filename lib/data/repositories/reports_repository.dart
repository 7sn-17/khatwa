import 'dart:convert';

import 'package:khatwa/core/errors/report_exception.dart';
import 'package:khatwa/data/models/admin_report.dart';
import 'package:khatwa/data/models/my_sanction_state.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The reports-and-penalties queue's one door to Supabase.
///
/// Thin by design: every method is one RPC and nothing else, because the server
/// owns the whole contract — app-admin-only report access, who may act on whom,
/// the required reason, the effects a penalty applies and the trail it leaves.
/// This class never decides permission; it carries the server's answer or its
/// named refusal.
class ReportsRepository {
  /// The queue — app admin only on the server. [groupId] null reads every group
  /// (plus global reports); a named group filters to that group.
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

  /// Deletes a report from the log (group report or global report) — app
  /// admin only on the server, audited as `report_deleted`.
  Future<void> deleteReport(String reportId) =>
      _rpc('admin_report_delete', <String, Object?>{'p_report': reportId});

  /// Records a penalty **and applies it** in the same transaction.
  ///
  /// [preset] is the admin's chosen length (`24h`, `7d`, `30d`). The server
  /// turns it into `ends_at` itself; this client never sends a window, because
  /// an arbitrary one is refused by name.
  Future<AdminPenalty> applyPenalty({
    required String scope,
    required String userId,
    required String type,
    required String reason,
    String? groupId,
    Map<String, Object?>? params,
    String? preset,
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
        'p_preset': preset,
        'p_report_id': reportId,
      }),
    ),
  );

  /// The caller's own sanction state — one small read for the blocked-action
  /// notice. Nothing here goes through a list or another member.
  Future<MySanctionState> fetchMySanctionState() async {
    final data = await _rpc('my_sanction_state', const <String, Object?>{});
    if (data is Map<String, Object?>) return MySanctionState.fromJson(data);
    return MySanctionState.none;
  }

  /// Files a report against a member the caller shares **no** group with.
  ///
  /// The leaderboard is app-wide, so this is the one report path that needs no
  /// group; `report_member` stays the group path. The server owns every rule:
  /// the target must exist, may not be the caller, one open report per pair
  /// (so a double tap is idempotent, not a duplicate), five a day, and a
  /// suspended member cannot file at all. Only the app admin reads the result.
  Future<void> reportUser({
    required String userId,
    required String category,
    required String reason,
    String? details,
  }) async {
    try {
      await _rpc('report_user_global', <String, Object?>{
        'p_user': userId,
        'p_reason': reason,
        'p_details': details,
        'p_category': category,
      });
    } on PostgrestException catch (error) {
      throw ReportException(_mapReportError(error.message));
    }
  }

  /// The server's own names, in the order they are worth checking.
  static const List<(String, ReportError)> _reportCodes =
      <(String, ReportError)>[
        ('not_authenticated', ReportError.notSignedIn),
        ('account_suspended', ReportError.suspended),
        ('target_not_found', ReportError.targetMissing),
        ('report_limit', ReportError.limit),
      ];

  static ReportError _mapReportError(String message) {
    for (final (needle, error) in _reportCodes) {
      if (message.contains(needle)) return error;
    }
    return ReportError.unknown;
  }

  /// The penalties list; [groupId] optionally filters one group, [activeOnly]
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

  /// Zeroes a member's points, inside one group or across the app.
  ///
  /// The scope and the reason are the caller's; the server computes the cutoff
  /// and writes the marker the recompute paths respect, so a reset can never be
  /// resurrected by the next points pass. An app admin may pass
  /// `scope: 'global'`; a group admin's reach ends inside their own group, and
  /// the server refuses the rest.
  Future<void> resetMemberPoints({
    required String userId,
    required String scope,
    required String reason,
    String? groupId,
  }) => _rpc('admin_reset_user_points', <String, Object?>{
    'p_group': groupId,
    'p_user': userId,
    'p_scope': scope,
    'p_reason': reason,
  });

  /// Moves a member's reading position back to the start of the scope.
  Future<void> resetMemberPages({
    required String userId,
    required String scope,
    required String reason,
    String? groupId,
  }) => _rpc('admin_reset_user_pages', <String, Object?>{
    'p_group': groupId,
    'p_user': userId,
    'p_scope': scope,
    'p_reason': reason,
  });

  /// Adjusts a member's lifetime points and/or pages (app admin only, global).
  ///
  /// A null target leaves that dimension out of the request; the server
  /// interprets a pages reduction with [autoPoints] as remove-newest-pages and
  /// recompute, while explicit/additional values become durable adjustments.
  Future<Map<String, Object?>> adjustMemberTotals({
    required String userId,
    required String reason,
    int? pagesTarget,
    int? pointsTarget,
    bool autoPoints = false,
    int? readingPage,
  }) async => _jsonMap(
    await _rpc('admin_adjust_user_totals', <String, Object?>{
      'p_user': userId,
      'p_reason': reason,
      'p_pages_target': pagesTarget,
      'p_points_target': pointsTarget,
      'p_auto_points': autoPoints,
      'p_reading_page': readingPage,
    }),
  );

  /// Increases a member's pages/points distributed over chosen past/today days.
  ///
  /// Each entry is `{day: 'yyyy-MM-dd', pages: int, points: int}`. Future days
  /// are refused by the server; pages and points are independent.
  Future<Map<String, Object?>> adjustMemberDays({
    required String userId,
    required String reason,
    required List<Map<String, Object?>> days,
    int? readingPage,
  }) async => _jsonMap(
    await _rpc('admin_adjust_member_days', <String, Object?>{
      'p_user': userId,
      'p_reason': reason,
      'p_days': days,
      'p_reading_page': readingPage,
    }),
  );

  /// Resets the member's whole progress account-wide while preserving the
  /// account, group membership/roles, settings, bookmarks and badges.
  Future<void> resetMemberAll({
    required String userId,
    required String reason,
  }) => _rpc('admin_reset_user_all', <String, Object?>{
    'p_user': userId,
    'p_reason': reason,
  });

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

  /// A single jsonb object returned by an RPC (some gateways wrap it in a
  /// one-element list).
  static Map<String, Object?> _jsonMap(Object? data) {
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    if (row is Map<String, Object?>) return row;
    if (row is Map) return Map<String, Object?>.from(row);
    return const <String, Object?>{};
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
