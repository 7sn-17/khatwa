import 'dart:async';

import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sends adhkar and page-reading facts to the server, keeping them in the one
/// durable ordered offline queue when there is no connection.
class ReadingActivitySync {
  /// Creates the sync service.
  ReadingActivitySync(this._prefs, this._repository, this._onChanged);

  final SharedPreferences _prefs;
  final ReadingActivityRepository _repository;
  final void Function(String? groupId) _onChanged;

  late final OfflineQueueStore _queue = OfflineQueueStore(_prefs);

  /// Records one completed dhikr item; queues it when offline.
  Future<void> recordAdhkar(AdhkarItemEvent event) async {
    try {
      await _repository.recordAdhkarItem(event);
      _onChanged(null);
    } on ReadingActivityRejected {
      // A permanent refusal (too fast / too old) is dropped.
    } on Object {
      await _queue.add(
        kind: OfflineActionKind.recordAdhkar,
        at: event.completedAt,
        data: event.toJson(),
      );
      _onChanged(null);
    }
  }

  /// Records one page actually shown in a wird assignment; queues it offline.
  Future<void> recordPage(PageReadEvent event) async {
    final assignmentId = event.assignmentId;
    try {
      if (assignmentId == null || assignmentId.isEmpty) {
        await _repository.recordPageDisplay(event);
        return;
      }
      final inserted = await _repository.recordReadingPage(
        assignmentId: assignmentId,
        page: event.page,
        shownAt: event.shownAt,
      );
      if (inserted) _onChanged(event.groupId);
    } on ReadingActivityRejected {
      // A permanent refusal is dropped.
    } on Object {
      if (assignmentId == null || assignmentId.isEmpty) return;
      await _queue.add(
        kind: OfflineActionKind.recordPage,
        groupId: event.groupId,
        at: event.shownAt,
        data: <String, Object?>{
          'assignment_id': assignmentId,
          'page': event.page,
          'shown_at': event.shownAt.toUtc().toIso8601String(),
        },
      );
      _onChanged(event.groupId);
    }
  }

  /// Tries to send everything queued while offline. Fail-soft; the queue is
  /// drained in real action order, including wird/bid actions.
  Future<void> syncPending() async {
    final engine = OfflineSyncEngine(
      _prefs,
      readingRepository: _repository,
      onChanged: _onChanged,
    );
    await engine.syncNow();
  }
}
