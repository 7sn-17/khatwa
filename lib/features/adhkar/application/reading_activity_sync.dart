import 'dart:async';
import 'dart:convert';

import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Sends adhkar and page-display facts to the server, keeping the ones made
/// offline in a bounded queue (accepted by the server within 48 hours).
class ReadingActivitySync {
  /// Creates the sync service.
  ReadingActivitySync(this._prefs, this._repository, this._onChanged);

  final SharedPreferences _prefs;
  final ReadingActivityRepository _repository;
  final void Function(String? groupId) _onChanged;

  static const String _adhkarKey = 'khatwa.reading.adhkar.pending.v1';
  static const String _pagesKey = 'khatwa.reading.pages.pending.v1';
  static const int _maxQueue = 200;

  bool _syncing = false;

  /// Records one completed dhikr item; queues it when offline.
  Future<void> recordAdhkar(AdhkarItemEvent event) async {
    try {
      await _repository.recordAdhkarItem(event);
      _onChanged(null);
    } on ReadingActivityRejected {
      // A permanent refusal (too fast / too old) is dropped.
    } on Object {
      await _append(_adhkarKey, event.toJson());
    }
  }

  /// Records one page actually shown in a wird assignment; queues it offline.
  ///
  /// Old queued events without an assignment id use the legacy no-op call
  /// once and are then dropped instead of being retried forever.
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
      await _append(_pagesKey, event.toJson());
    }
  }

  /// Tries to send everything queued while offline. Fail-soft.
  Future<void> syncPending() async {
    if (_syncing) return;
    _syncing = true;
    try {
      await _syncAdhkar();
      await _syncPages();
    } finally {
      _syncing = false;
    }
  }

  Future<void> _syncAdhkar() async {
    final raw = _readList(_adhkarKey);
    final waiting = <Map<String, Object?>>[];
    var sent = false;
    for (final item in raw) {
      final event = AdhkarItemEvent.fromJson(item);
      try {
        await _repository.recordAdhkarItem(event);
        sent = true;
      } on ReadingActivityRejected {
        // Drop permanently refused events.
      } on Object {
        waiting.add(item);
      }
    }
    await _writeList(_adhkarKey, waiting);
    if (sent) _onChanged(null);
  }

  Future<void> _syncPages() async {
    final raw = _readList(_pagesKey);
    final waiting = <Map<String, Object?>>[];
    final changedGroups = <String?>{};
    for (final item in raw) {
      final event = PageReadEvent.fromJson(item);
      final assignmentId = event.assignmentId;
      try {
        if (assignmentId == null || assignmentId.isEmpty) {
          await _repository.recordPageDisplay(event);
          continue;
        }
        final inserted = await _repository.recordReadingPage(
          assignmentId: assignmentId,
          page: event.page,
          shownAt: event.shownAt,
        );
        if (inserted) changedGroups.add(event.groupId);
      } on ReadingActivityRejected {
        // Drop permanently refused events.
      } on Object {
        waiting.add(item);
      }
    }
    await _writeList(_pagesKey, waiting);
    for (final groupId in changedGroups) {
      _onChanged(groupId);
    }
  }

  List<Map<String, Object?>> _readList(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return <Map<String, Object?>>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, Object?>>[];
      return <Map<String, Object?>>[
        for (final item in decoded)
          if (item is Map<String, Object?>) item,
      ];
    } on Object {
      return <Map<String, Object?>>[];
    }
  }

  Future<void> _append(String key, Map<String, Object?> item) async {
    final list = _readList(key)..add(item);
    if (list.length > _maxQueue) {
      list.removeRange(0, list.length - _maxQueue);
    }
    await _writeList(key, list);
  }

  Future<void> _writeList(String key, List<Map<String, Object?>> items) async {
    if (items.isEmpty) {
      await _prefs.remove(key);
      return;
    }
    await _prefs.setString(key, jsonEncode(items));
  }
}
