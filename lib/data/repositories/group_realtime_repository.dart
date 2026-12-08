import 'dart:async';

import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/models/group_assignment_change.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase Realtime for the group screens (PRD §15.3).
///
/// One channel per group (`group:{group_id}`) and an event only when a row
/// actually changes — the server pushes, the app never polls. Subscribing opens
/// the channel; cancelling the last listener closes it again.
class GroupRealtimeRepository {
  /// The assignment changes of [groupId], as they happen.
  Stream<GroupAssignmentChange> watch(String groupId) {
    final client = SupabaseService.client;
    late final RealtimeChannel channel;
    late final StreamController<GroupAssignmentChange> controller;

    controller = StreamController<GroupAssignmentChange>(
      onListen: () {
        // `subscribe()` returns the channel (not a Future), so it is cascaded
        // rather than awaited; subscribe errors surface through the stream.
        channel =
            client
                .channel('group:$groupId')
                .onPostgresChanges(
                  event: PostgresChangeEvent.all,
                  schema: 'public',
                  table: 'daily_assignments',
                  filter: PostgresChangeFilter(
                    type: PostgresChangeFilterType.eq,
                    column: 'group_id',
                    value: groupId,
                  ),
                  callback: (payload) {
                    final change = _fromPayload(payload);
                    if (change != null && !controller.isClosed) {
                      controller.add(change);
                    }
                  },
                )
              ..subscribe();
      },
      onCancel: () => unawaited(client.removeChannel(channel)),
    );

    return controller.stream;
  }

  static GroupAssignmentChange? _fromPayload(PostgresChangePayload payload) {
    final row = payload.newRecord;
    final userId = row['user_id'];
    if (userId is! String) return null;
    return GroupAssignmentChange(
      userId: userId,
      status: statusFromRow(row['status'] as String?),
      startPage: row['start_page'] as int?,
      endPage: row['end_page'] as int?,
    );
  }

  /// Maps a `daily_assignments.status` value to what the UI shows.
  static DayStatus statusFromRow(String? raw) => switch (raw) {
    'completed' => DayStatus.finished,
    'pending' => DayStatus.pending,
    'missed' => DayStatus.missed,
    'frozen' => DayStatus.frozen,
    _ => DayStatus.none,
  };
}
