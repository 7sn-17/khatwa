import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// One finish made without internet, waiting to reach the server (PRD §7.4).
class PendingCompletion {
  /// Creates a pending completion.
  const PendingCompletion({
    required this.assignmentId,
    required this.groupId,
    required this.idempotencyKey,
    required this.clientTime,
    required this.startPage,
    required this.endPage,
  });

  /// Decodes a stored entry.
  factory PendingCompletion.fromJson(Map<String, Object?> json) =>
      PendingCompletion(
        assignmentId: json['assignmentId']! as String,
        groupId: json['groupId']! as String,
        idempotencyKey: json['idempotencyKey']! as String,
        clientTime: DateTime.parse(json['clientTime']! as String),
        startPage: json['startPage']! as int,
        endPage: json['endPage']! as int,
      );

  /// The assignment to finish.
  final String assignmentId;

  /// The group it belongs to.
  final String groupId;

  /// The key that makes a retry count once (PRD §7.4).
  final String idempotencyKey;

  /// The real finish time; the server still decides the day (PRD §7.4).
  final DateTime clientTime;

  /// First page of the wird, kept so the screen still reads well offline.
  final int startPage;

  /// Last page of the wird.
  final int endPage;

  /// Encodes this entry for local storage.
  Map<String, Object?> toJson() => {
    'assignmentId': assignmentId,
    'groupId': groupId,
    'idempotencyKey': idempotencyKey,
    'clientTime': clientTime.toIso8601String(),
    'startPage': startPage,
    'endPage': endPage,
  };
}

/// A small local queue of finishes made without internet (PRD §7.4, §15.4).
///
/// It is deliberately dumb: the idempotency key means replaying an entry can
/// never double-count, so a repeated or late sync is harmless.
class PendingWirdStore {
  /// Creates a store over the given preferences.
  PendingWirdStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _key = 'pending_wird_completions';

  /// All queued finishes, oldest first.
  List<PendingCompletion> load() {
    final raw = _preferences.getStringList(_key) ?? const <String>[];
    final entries = <PendingCompletion>[];
    for (final item in raw) {
      try {
        entries.add(
          PendingCompletion.fromJson(jsonDecode(item) as Map<String, Object?>),
        );
      } on Object {
        // Ignore one corrupted entry rather than wedging the whole queue.
      }
    }
    return entries;
  }

  /// The queued finish for [groupId], if any.
  PendingCompletion? forGroup(String groupId) {
    for (final entry in load()) {
      if (entry.groupId == groupId) return entry;
    }
    return null;
  }

  /// Adds [completion], replacing any earlier finish of the same assignment.
  Future<void> add(PendingCompletion completion) async {
    await _write([
      for (final entry in load())
        if (entry.assignmentId != completion.assignmentId) entry,
      completion,
    ]);
  }

  /// Removes the queued finish for [assignmentId], if any.
  Future<void> remove(String assignmentId) async {
    await _write([
      for (final entry in load())
        if (entry.assignmentId != assignmentId) entry,
    ]);
  }

  /// Forgets every queued finish — sign-out, where the queue belongs to the
  /// account that just left (owner's report, 2026-12-15: it survived and was
  /// replayed for the next one).
  Future<void> clear() => _preferences.remove(_key);

  Future<void> _write(List<PendingCompletion> entries) =>
      _preferences.setStringList(_key, [
        for (final entry in entries) jsonEncode(entry.toJson()),
      ]);
}
