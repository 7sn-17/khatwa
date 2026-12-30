import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/week_day_summary.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Reads and writes the daily wird through the Phase 1.3 RPCs (PRD §7).
///
/// Writes always go through `SECURITY DEFINER` functions: the server decides
/// the day and enforces idempotency, so a changed phone clock cannot cheat
/// (PRD §7.3, §7.4).
class WirdRepository {
  /// Today's assignment for [groupId], or null when it has not been created yet
  /// (for example before the 06:00 distribution). "Today" is the server's day,
  /// never the device clock.
  Future<DailyAssignment?> fetchToday(String groupId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_today_assignment',
      params: {'p_group': groupId},
    );
    if (data is List) {
      if (data.isEmpty) return null;
      return DailyAssignment.fromJson(data.first as Map<String, dynamic>);
    }
    if (data is Map<String, dynamic>) {
      return DailyAssignment.fromJson(data);
    }
    return null;
  }

  /// Marks the assignment finished and returns it. Idempotent per assignment:
  /// pressing again, or syncing an offline finish twice, counts once.
  ///
  /// [clientTime] is the real finish time for an offline sync; the server still
  /// decides the day (PRD §7.4).
  Future<DailyAssignment> complete({
    required String assignmentId,
    required String idempotencyKey,
    DateTime? clientTime,
  }) async {
    final data = await _rpc('complete_wird', {
      'p_assignment': assignmentId,
      'p_idempotency_key': idempotencyKey,
      'p_client_time': clientTime?.toUtc().toIso8601String(),
    });
    return _asAssignment(data);
  }

  /// Cancels a finish; online the same day only, offline-synced on its own day.
  Future<DailyAssignment> undo(
    String assignmentId, {
    DateTime? clientTime,
  }) async {
    final data = await _rpc('undo_wird', <String, Object?>{
      'p_assignment': assignmentId,
      'p_client_time': clientTime?.toUtc().toIso8601String(),
    });
    return _asAssignment(data);
  }

  /// The caller's last seven `Asia/Damascus` days in [groupId]: status, pages
  /// read and points earned, oldest first.
  ///
  /// The Today screen's week strip and today's points. `points_ledger` is
  /// private, so the server answers with the caller's own week only.
  Future<List<WeekDaySummary>> fetchWeekSummary(String groupId) async {
    final data = await SupabaseService.client.rpc<Object?>(
      'my_week_summary',
      params: {'p_group': groupId},
    );
    if (data is! List) return const <WeekDaySummary>[];
    return <WeekDaySummary>[
      for (final row in data)
        WeekDaySummary.fromJson(row as Map<String, dynamic>),
    ];
  }

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw WirdException(_mapError(error.message));
    }
  }

  static DailyAssignment _asAssignment(Object? data) {
    final row = data is List ? data.first : data;
    return DailyAssignment.fromJson(row! as Map<String, dynamic>);
  }

  static WirdError _mapError(String message) {
    if (message.contains('account_suspended')) return WirdError.suspended;
    if (message.contains('not_your_assignment')) return WirdError.notYours;
    if (message.contains('wrong_day')) return WirdError.wrongDay;
    if (message.contains('undo_after_midnight')) {
      return WirdError.undoAfterMidnight;
    }
    if (message.contains('invalid_key')) return WirdError.invalidKey;
    if (message.contains('not_authenticated')) {
      return WirdError.notAuthenticated;
    }
    return WirdError.unknown;
  }
}
