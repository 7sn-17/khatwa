import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/data/repositories/wird_repository.dart';
import 'package:khatwa/logic/services/mazayada_session_store.dart';
import 'package:khatwa/logic/services/pending_completions_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

/// One durable offline action, kept in the exact order it happened.
class OfflineAction {
  const OfflineAction({
    required this.id,
    required this.kind,
    required this.seq,
    required this.at,
    required this.data,
    this.groupId,
  });

  factory OfflineAction.fromJson(Map<String, Object?> json) => OfflineAction(
    id: json['id']! as String,
    kind: OfflineActionKind.parse(json['kind'] as String?),
    seq: (json['seq'] as num?)?.toInt() ?? 0,
    at:
        DateTime.tryParse('${json['at']}')?.toUtc() ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    groupId: json['group_id'] as String?,
    data: Map<String, Object?>.from(
      (json['data'] as Map?) ?? const <String, Object?>{},
    ),
  );

  final String id;
  final OfflineActionKind kind;
  final int seq;
  final DateTime at;
  final String? groupId;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.wire,
    'seq': seq,
    'at': at.toUtc().toIso8601String(),
    if (groupId != null) 'group_id': groupId,
    'data': data,
  };
}

enum OfflineActionKind {
  completeWird('complete_wird'),
  undoWird('undo_wird'),
  placeBid('place_bid'),
  cancelBid('cancel_bid'),
  completeMazayada('complete_mazayada'),
  recordMazayadaSession('record_mazayada_session'),
  recordPage('record_page'),
  recordAdhkar('record_adhkar');

  OfflineActionKind(this.wire);
  final String wire;

  static OfflineActionKind parse(String? raw) {
    for (final value in OfflineActionKind.values) {
      if (value.wire == raw) return value;
    }
    return OfflineActionKind.recordPage;
  }
}

/// Persistent, ordered, corruption-tolerant queue (SharedPreferences-backed).
class OfflineQueueStore {
  OfflineQueueStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _key = 'khatwa.offline.actions.v1';
  static const String _seqKey = 'khatwa.offline.seq.v1';
  static const int maxActions = 2000;

  List<OfflineAction> readAll() {
    final raw = _preferences.getStringList(_key) ?? const <String>[];
    final entries = <OfflineAction>[];
    for (final item in raw) {
      try {
        entries.add(
          OfflineAction.fromJson(
            Map<String, Object?>.from(jsonDecode(item) as Map),
          ),
        );
      } on Object {
        // One corrupt entry is skipped; the rest still sync.
      }
    }
    entries.sort((a, b) {
      final bySeq = a.seq.compareTo(b.seq);
      return bySeq != 0 ? bySeq : a.at.compareTo(b.at);
    });
    return entries;
  }

  int get pendingCount => readAll().length;

  List<OfflineAction> forGroup(String groupId) =>
      readAll().where((a) => a.groupId == groupId).toList();

  Future<OfflineAction> add({
    required OfflineActionKind kind,
    required Map<String, Object?> data,
    DateTime? at,
    String? groupId,
    String? id,
  }) async {
    final all = readAll();
    var maxSeq = _preferences.getInt(_seqKey) ?? 0;
    for (final existing in all) {
      if (existing.seq > maxSeq) maxSeq = existing.seq;
    }
    final seq = maxSeq + 1;
    final when = (at ?? DateTime.now()).toUtc();
    final action = OfflineAction(
      id: id ?? '${when.microsecondsSinceEpoch}-$seq',
      kind: kind,
      seq: seq,
      at: when,
      groupId: groupId,
      data: data,
    );
    all.add(action);
    if (all.length > maxActions) {
      // Keep the newest bounded window; older actions are dropped only when
      // the queue is absurdly large, never one at a time in normal use.
      all.removeRange(0, all.length - maxActions);
    }
    await _write(all);
    await _preferences.setInt(_seqKey, seq);
    return action;
  }

  Future<void> remove(String id) async {
    final remaining = readAll().where((a) => a.id != id).toList();
    await _write(remaining);
  }

  Future<void> removeWhere(bool Function(OfflineAction) test) async {
    final remaining = readAll().where((a) => !test(a)).toList();
    await _write(remaining);
  }

  Future<void> clear() async {
    await _preferences.remove(_key);
    await _preferences.remove(_seqKey);
    // Legacy per-feature queues belong to the same account too.
    await _preferences.remove('khatwa.reading.pages.pending.v1');
    await _preferences.remove('khatwa.reading.adhkar.pending.v1');
  }

  Future<void> _write(List<OfflineAction> actions) async {
    if (actions.isEmpty) {
      await _preferences.remove(_key);
      return;
    }
    await _preferences.setStringList(_key, <String>[
      for (final action in actions) jsonEncode(action.toJson()),
    ]);
  }
}

/// Result of a mutation: sent alive, or durably queued.
class OfflineMutationResult {
  const OfflineMutationResult({required this.queued, this.serverValue});
  final bool queued;
  final int? serverValue;
}

class OfflineSyncSummary {
  const OfflineSyncSummary({
    required this.synced,
    required this.dropped,
    required this.remaining,
    required this.stoppedOffline,
  });
  final int synced;
  final int dropped;
  final int remaining;
  final bool stoppedOffline;

  bool get hadWork => synced > 0 || dropped > 0;
}

/// Order-preserving runner + high-level offline-aware mutations.
class OfflineSyncEngine {
  OfflineSyncEngine(
    this.preferences, {
    WirdRepository? wirdRepository,
    PointsRepository? pointsRepository,
    ReadingActivityRepository? readingRepository,
    this.onChanged,
    this.onOffline,
  }) : _wird = wirdRepository ?? WirdRepository(),
       _points = pointsRepository ?? PointsRepository(),
       _reading = readingRepository ?? ReadingActivityRepository(),
       store = OfflineQueueStore(preferences);

  final SharedPreferences preferences;
  final WirdRepository _wird;
  final PointsRepository _points;
  final ReadingActivityRepository _reading;
  final OfflineQueueStore store;
  final void Function(String? groupId)? onChanged;
  final void Function()? onOffline;

  static bool _running = false;

  PendingWirdStore get _pendingWird => PendingWirdStore(preferences);
  MazayadaSessionStore get _mazayada => MazayadaSessionStore(preferences);

  int get pendingCount => store.pendingCount;
  List<OfflineAction> pendingForGroup(String groupId) =>
      store.forGroup(groupId);

  Future<OfflineAction> queueCompleteWird({
    required String assignmentId,
    required String groupId,
    required String idempotencyKey,
    required DateTime clientTime,
  }) => store.add(
    kind: OfflineActionKind.completeWird,
    groupId: groupId,
    at: clientTime,
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'idempotency_key': idempotencyKey,
      'client_time': clientTime.toUtc().toIso8601String(),
    },
  );

  Future<OfflineAction> queueUndoWird({
    required String assignmentId,
    required String groupId,
    required DateTime clientTime,
  }) => store.add(
    kind: OfflineActionKind.undoWird,
    groupId: groupId,
    at: clientTime,
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'client_time': clientTime.toUtc().toIso8601String(),
    },
  );

  Future<OfflineAction> queuePlaceBid({
    required String assignmentId,
    required String groupId,
    required int extraPages,
    required DateTime clientTime,
    int? startPage,
    int? endPage,
  }) => store.add(
    kind: OfflineActionKind.placeBid,
    groupId: groupId,
    at: clientTime,
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'extra_pages': extraPages,
      'client_time': clientTime.toUtc().toIso8601String(),
      'start_page': ?startPage,
      'end_page': ?endPage,
    },
  );

  Future<OfflineAction> queueCancelBid({
    required String bidId,
    required String groupId,
    required DateTime clientTime,
    String? assignmentId,
  }) => store.add(
    kind: OfflineActionKind.cancelBid,
    groupId: groupId,
    at: clientTime,
    data: <String, Object?>{
      'bid_id': bidId,
      'client_time': clientTime.toUtc().toIso8601String(),
      'assignment_id': ?assignmentId,
    },
  );

  Future<OfflineAction> queueCompleteMazayada({
    required String assignmentId,
    required String groupId,
    required DateTime clientTime,
  }) => store.add(
    kind: OfflineActionKind.completeMazayada,
    groupId: groupId,
    at: clientTime,
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'client_time': clientTime.toUtc().toIso8601String(),
    },
  );

  Future<OfflineAction> queueMazayadaSession({
    required String assignmentId,
    required String groupId,
    required List<int> pages,
    required DateTime startedAt,
    required String idempotencyKey,
    DateTime? queuedAt,
  }) => store.add(
    kind: OfflineActionKind.recordMazayadaSession,
    groupId: groupId,
    at: queuedAt ?? DateTime.now(),
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'pages': pages,
      'started_at': startedAt.toUtc().toIso8601String(),
      'idempotency_key': idempotencyKey,
    },
  );

  Future<OfflineAction> queuePage({
    required String assignmentId,
    required String groupId,
    required int page,
    required DateTime shownAt,
  }) => store.add(
    kind: OfflineActionKind.recordPage,
    groupId: groupId,
    at: shownAt,
    data: <String, Object?>{
      'assignment_id': assignmentId,
      'page': page,
      'shown_at': shownAt.toUtc().toIso8601String(),
    },
  );

  Future<OfflineAction> queueAdhkar(AdhkarItemEvent event) => store.add(
    kind: OfflineActionKind.recordAdhkar,
    at: event.completedAt,
    data: event.toJson(),
  );

  Future<void> removeQueuedCompleteWird(String assignmentId) =>
      store.removeWhere(
        (a) =>
            a.kind == OfflineActionKind.completeWird &&
            a.data['assignment_id'] == assignmentId,
      );

  Future<void> removeQueuedPlaceBids(String groupId, String? assignmentId) =>
      store.removeWhere(
        (a) =>
            a.kind == OfflineActionKind.placeBid &&
            a.groupId == groupId &&
            (assignmentId == null || a.data['assignment_id'] == assignmentId),
      );

  /// Online first; offline is queued without losing the user's action.
  Future<OfflineMutationResult> placeBid({
    required String assignmentId,
    required String groupId,
    required int extraPages,
    int? startPage,
    int? endPage,
  }) async {
    final now = DateTime.now();
    try {
      await _points.placeBid(
        assignmentId: assignmentId,
        extraPages: extraPages,
        clientTime: now,
      );
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: false);
    } on PointsException catch (error) {
      if (error.error != PointsError.offline) rethrow;
      onOffline?.call();
      await queuePlaceBid(
        assignmentId: assignmentId,
        groupId: groupId,
        extraPages: extraPages,
        clientTime: now,
        startPage: startPage,
        endPage: endPage,
      );
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: true);
    }
  }

  Future<OfflineMutationResult> cancelBid({
    required String bidId,
    required String groupId,
    required String assignmentId,
  }) async {
    if (bidId.startsWith('offline:')) {
      // A bid created only on this device: cancelling it simply removes the
      // queued creation instead of sending a server id it never had.
      await removeQueuedPlaceBids(groupId, assignmentId);
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: true);
    }
    final now = DateTime.now();
    try {
      await _points.cancelBid(bidId, clientTime: now);
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: false);
    } on PointsException catch (error) {
      if (error.error != PointsError.offline) rethrow;
      onOffline?.call();
      await removeQueuedPlaceBids(groupId, assignmentId);
      await queueCancelBid(
        bidId: bidId,
        groupId: groupId,
        assignmentId: assignmentId,
        clientTime: now,
      );
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: true);
    }
  }

  Future<OfflineMutationResult> completeMazayada({
    required String assignmentId,
    required String groupId,
  }) async {
    final now = DateTime.now();
    try {
      final confirmed = await _points.completeMazayada(
        assignmentId,
        clientTime: now,
      );
      onChanged?.call(groupId);
      return OfflineMutationResult(queued: false, serverValue: confirmed);
    } on PointsException catch (error) {
      if (error.error != PointsError.offline) rethrow;
      onOffline?.call();
      await queueCompleteMazayada(
        assignmentId: assignmentId,
        groupId: groupId,
        clientTime: now,
      );
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: true);
    }
  }

  Future<OfflineMutationResult> recordMazayadaSession({
    required String assignmentId,
    required String groupId,
    required List<int> pages,
    required DateTime startedAt,
    required String idempotencyKey,
  }) async {
    try {
      final recorded = await _points.recordMazayada(
        assignmentId: assignmentId,
        pages: pages,
        startedAt: startedAt,
        idempotencyKey: idempotencyKey,
      );
      onChanged?.call(groupId);
      return OfflineMutationResult(queued: false, serverValue: recorded);
    } on PointsException catch (error) {
      final retryable =
          error.error == PointsError.offline ||
          error.error == PointsError.finishWirdFirst;
      if (!retryable) rethrow;
      if (error.error == PointsError.offline) onOffline?.call();
      await queueMazayadaSession(
        assignmentId: assignmentId,
        groupId: groupId,
        pages: pages,
        startedAt: startedAt,
        idempotencyKey: idempotencyKey,
      );
      onChanged?.call(groupId);
      return const OfflineMutationResult(queued: true);
    }
  }

  /// Drains the queue in order; stops at the first retryable failure so later
  /// actions can never overtake an earlier one.
  Future<OfflineSyncSummary> syncNow() async {
    if (_running) {
      return OfflineSyncSummary(
        synced: 0,
        dropped: 0,
        remaining: store.pendingCount,
        stoppedOffline: false,
      );
    }
    _running = true;
    var synced = 0;
    var dropped = 0;
    var stoppedOffline = false;
    try {
      await _adoptLegacyQueues();
      final actions = store.readAll();
      for (var i = 0; i < actions.length; i++) {
        final action = actions[i];
        try {
          await _dispatch(action, earlier: actions.take(i).toList());
          await store.remove(action.id);
          await _clearLegacyEntry(action);
          synced++;
          onChanged?.call(action.groupId);
        } on Object catch (error) {
          final retryable =
              _retryable(error) &&
              !_dependencyDeadEnd(error, action, actions.take(i));
          if (retryable) {
            stoppedOffline = true;
            onOffline?.call();
            break;
          }
          // A server refusal/expired action: drop it so it cannot wedge the
          // queue forever; later actions continue in order.
          await store.remove(action.id);
          await _clearLegacyEntry(action);
          dropped++;
          onChanged?.call(action.groupId);
        }
      }
    } finally {
      _running = false;
    }
    return OfflineSyncSummary(
      synced: synced,
      dropped: dropped,
      remaining: store.pendingCount,
      stoppedOffline: stoppedOffline,
    );
  }

  String _str(OfflineAction action, String key) =>
      action.data[key]?.toString() ?? '';

  int _int(OfflineAction action, String key) {
    final value = action.data[key];
    return value is num ? value.toInt() : 0;
  }

  DateTime _date(OfflineAction action, String key) =>
      DateTime.parse(_str(action, key));

  Future<void> _dispatch(
    OfflineAction action, {
    required List<OfflineAction> earlier,
  }) async {
    final d = action.data;
    switch (action.kind) {
      case OfflineActionKind.completeWird:
        await _wird.complete(
          assignmentId: _str(action, 'assignment_id'),
          idempotencyKey: _str(action, 'idempotency_key'),
          clientTime: _date(action, 'client_time'),
        );
      case OfflineActionKind.undoWird:
        await _wird.undo(
          _str(action, 'assignment_id'),
          clientTime: _date(action, 'client_time'),
        );
      case OfflineActionKind.placeBid:
        await _points.placeBid(
          assignmentId: _str(action, 'assignment_id'),
          extraPages: _int(action, 'extra_pages'),
          clientTime: _date(action, 'client_time'),
        );
      case OfflineActionKind.cancelBid:
        await _points.cancelBid(
          _str(action, 'bid_id'),
          clientTime: _date(action, 'client_time'),
        );
      case OfflineActionKind.completeMazayada:
        await _points.completeMazayada(
          _str(action, 'assignment_id'),
          clientTime: _date(action, 'client_time'),
        );
      case OfflineActionKind.recordMazayadaSession:
        await _points.recordMazayada(
          assignmentId: _str(action, 'assignment_id'),
          pages: <int>[
            for (final p in (d['pages'] as List<dynamic>? ?? const []))
              if (p is num) p.toInt(),
          ],
          startedAt: _date(action, 'started_at'),
          idempotencyKey: _str(action, 'idempotency_key'),
        );
      case OfflineActionKind.recordPage:
        await _reading.recordReadingPage(
          assignmentId: _str(action, 'assignment_id'),
          page: _int(action, 'page'),
          shownAt: DateTime.tryParse(_str(action, 'shown_at')),
        );
      case OfflineActionKind.recordAdhkar:
        await _reading.recordAdhkarItem(AdhkarItemEvent.fromJson(d));
    }
  }

  String? _assignmentOf(OfflineAction action) =>
      action.data['assignment_id'] as String?;

  bool _dependencyDeadEnd(
    Object error,
    OfflineAction action,
    Iterable<OfflineAction> earlier,
  ) {
    if (error is PointsException &&
        error.error == PointsError.finishWirdFirst) {
      final assignment = _assignmentOf(action);
      if (assignment == null) return true;
      final hasEarlierFinish = earlier.any(
        (a) =>
            a.kind == OfflineActionKind.completeWird &&
            _assignmentOf(a) == assignment,
      );
      return !hasEarlierFinish &&
          _pendingWird.forGroup(action.groupId ?? '')?.assignmentId !=
              assignment;
    }
    return false;
  }

  bool _retryable(Object error) {
    if (error is PointsException) {
      return error.error == PointsError.offline ||
          error.error == PointsError.finishWirdFirst;
    }
    if (error is WirdException) {
      return error.error == WirdError.unknown;
    }
    if (error is ReadingActivityRejected) return false;
    if (error is SocketException ||
        error is TimeoutException ||
        error is HttpException ||
        error is http.ClientException) {
      return true;
    }
    if (error is PostgrestException) {
      final code = int.tryParse(error.code ?? '');
      return code != null && code >= 500;
    }
    return true;
  }

  Future<void> _clearLegacyEntry(OfflineAction action) async {
    final d = action.data;
    if (action.kind == OfflineActionKind.completeWird) {
      await _pendingWird.remove(d['assignment_id']! as String);
    } else if (action.kind == OfflineActionKind.recordMazayadaSession) {
      final key = d['idempotency_key'] as String?;
      if (key != null) await _mazayada.removePendingKey(key);
    }
  }

  /// Imports entries from the older per-feature stores once, keeping their
  /// real timestamps and ordering, so upgrades never lose queued actions.
  Future<void> _adoptLegacyQueues() async {
    final existing = store.readAll();
    final keys = existing
        .map((a) => '${a.kind.wire}:${a.data['idempotency_key'] ?? a.id}')
        .toSet();

    for (final pending in _pendingWird.load()) {
      final key = 'complete_wird:${pending.idempotencyKey}';
      if (keys.contains(key)) continue;
      await store.add(
        kind: OfflineActionKind.completeWird,
        groupId: pending.groupId,
        at: pending.clientTime,
        data: <String, Object?>{
          'assignment_id': pending.assignmentId,
          'idempotency_key': pending.idempotencyKey,
          'client_time': pending.clientTime.toUtc().toIso8601String(),
        },
      );
      keys.add(key);
    }
    for (final pending in _mazayada.readPending()) {
      final key = 'record_mazayada_session:${pending.idempotencyKey}';
      if (keys.contains(key)) continue;
      await store.add(
        kind: OfflineActionKind.recordMazayadaSession,
        groupId: pending.session.groupId,
        at: pending.session.startedAt,
        data: <String, Object?>{
          'assignment_id': pending.session.assignmentId,
          'pages': pending.session.pages,
          'started_at': pending.session.startedAt.toUtc().toIso8601String(),
          'idempotency_key': pending.idempotencyKey,
        },
      );
      keys.add(key);
    }
    for (final keyPair in <(String, OfflineActionKind)>[
      ('khatwa.reading.pages.pending.v1', OfflineActionKind.recordPage),
      ('khatwa.reading.adhkar.pending.v1', OfflineActionKind.recordAdhkar),
    ]) {
      final raw = preferences.getStringList(keyPair.$1);
      if (raw == null || raw.isEmpty) continue;
      for (final item in raw) {
        try {
          final map = Map<String, Object?>.from(jsonDecode(item) as Map);
          if (keyPair.$2 == OfflineActionKind.recordPage) {
            final assignmentId = map['assignment_id'] as String?;
            if (assignmentId == null || assignmentId.isEmpty) continue;
            await store.add(
              kind: OfflineActionKind.recordPage,
              groupId: map['group_id'] as String?,
              at:
                  DateTime.tryParse('${map['shown_at']}') ??
                  DateTime.now().toUtc(),
              data: <String, Object?>{
                'assignment_id': assignmentId,
                'page': (map['page'] as num?)?.toInt() ?? 1,
                'shown_at': '${map['shown_at']}',
              },
            );
          } else {
            final event = AdhkarItemEvent.fromJson(map);
            await queueAdhkar(event);
          }
        } on Object {
          // Ignore one corrupted legacy entry.
        }
      }
      await preferences.remove(keyPair.$1);
    }
  }

  /// Applies queued bid actions on top of the cached/server rows so an offline
  /// member sees their own bid immediately, exactly like the server state.
  List<GroupBid> applyBidOverlay(
    String groupId,
    List<GroupBid> serverRows, {
    required String userId,
    required String displayName,
    String? avatarUrl,
  }) {
    final actions = store
        .forGroup(groupId)
        .where(
          (a) =>
              a.kind == OfflineActionKind.placeBid ||
              a.kind == OfflineActionKind.cancelBid ||
              a.kind == OfflineActionKind.completeMazayada ||
              a.kind == OfflineActionKind.recordMazayadaSession,
        )
        .toList();
    if (actions.isEmpty) return serverRows;

    final rows = <GroupBid>[...serverRows];
    final index = rows.indexWhere((b) => b.isMe && !b.isTransfer);
    final mine = index >= 0 ? rows[index] : null;

    var completed = mine?.countedPages ?? 0;
    var active = mine?.activePages ?? 0;
    var activeStart = mine?.activeStartPage;
    var activeEnd = mine?.activeEndPage;
    var totalStart = mine?.startPage;
    var totalEnd = mine?.endPage;
    var activeId = mine?.activeBidId;
    var finishedAt = mine?.finishedAt;
    final rowId = mine?.id ?? 'offline:me:$groupId';

    for (final action in actions) {
      final d = action.data;
      switch (action.kind) {
        case OfflineActionKind.placeBid:
          final target = (d['extra_pages'] as num?)?.toInt() ?? 0;
          if (target <= 0) break;
          if (active > 0 && activeStart != null) {
            active = target;
            activeEnd = activeStart + active - 1;
          } else {
            final start =
                (d['start_page'] as num?)?.toInt() ?? ((totalEnd ?? 0) + 1);
            activeStart = start;
            active = target;
            activeEnd = (d['end_page'] as num?)?.toInt() ?? start + active - 1;
            activeId = 'offline:${action.id}';
          }
          totalStart = totalStart == null
              ? activeStart
              : (activeStart < totalStart ? activeStart : totalStart);
          totalEnd = totalEnd == null
              ? activeEnd
              : (activeEnd > totalEnd ? activeEnd : totalEnd);
          finishedAt = null;
        case OfflineActionKind.cancelBid:
          if (activeStart != null &&
              (activeId == d['bid_id'] ||
                  d['bid_id'] == 'offline:${action.id}')) {
            active = 0;
            activeStart = null;
            activeEnd = null;
            activeId = null;
          }
        case OfflineActionKind.completeMazayada:
          if (active > 0) {
            completed += active;
            active = 0;
            activeStart = null;
            activeEnd = null;
            activeId = null;
            finishedAt = action.at;
          }
        case OfflineActionKind.recordMazayadaSession:
          final pages = <int>[
            for (final p in (d['pages'] as List<dynamic>? ?? const []))
              (p as num).toInt(),
          ];
          if (pages.isNotEmpty) {
            completed += pages.length;
            final lo = pages.reduce((a, b) => a < b ? a : b);
            final hi = pages.reduce((a, b) => a > b ? a : b);
            totalStart = totalStart == null
                ? lo
                : (lo < totalStart ? lo : totalStart);
            totalEnd = totalEnd == null ? hi : (hi > totalEnd ? hi : totalEnd);
            finishedAt = action.at;
          }
        case OfflineActionKind.completeWird:
        case OfflineActionKind.undoWird:
        case OfflineActionKind.recordPage:
        case OfflineActionKind.recordAdhkar:
          break;
      }
    }

    final total = completed + active;
    final row = total <= 0
        ? null
        : GroupBid(
            id: rowId,
            userId: userId,
            displayName: mine?.displayName.isNotEmpty == true
                ? mine!.displayName
                : displayName,
            avatarUrl: mine?.avatarUrl ?? avatarUrl,
            extraPages: total,
            countedPages: completed,
            counts: active == 0,
            isMe: true,
            finishedAt: finishedAt,
            startPage: totalStart,
            endPage: totalEnd,
            activeBidId: active > 0 ? activeId : null,
            activePages: active,
            activeStartPage: active > 0 ? activeStart : null,
            activeEndPage: active > 0 ? activeEnd : null,
          );

    if (mine == null) {
      if (row != null) rows.add(row);
    } else if (row == null) {
      rows.removeAt(index);
    } else {
      rows[index] = row;
    }
    return rows;
  }
}
