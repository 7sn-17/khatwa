import 'dart:async';
import 'dart:math';

import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/core/models/day_status.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/models/daily_assignment.dart';
import 'package:khatwa/data/models/week_day_summary.dart';
import 'package:khatwa/data/repositories/wird_repository.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/group_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:khatwa/logic/providers/reminder_provider.dart';
import 'package:khatwa/logic/services/group_day_store.dart';
import 'package:khatwa/logic/services/pending_completions_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'wird_provider.g.dart';

/// The wird repository.
@riverpod
WirdRepository wirdRepository(Ref ref) => WirdRepository();

/// The local queue of finishes made offline.
@riverpod
PendingWirdStore pendingWirdStore(Ref ref) =>
    PendingWirdStore(ref.watch(sharedPreferencesProvider));

/// What a wird screen needs: today's wird, and any finish saved locally that is
/// still waiting to sync.
class WirdView {
  /// Creates a [WirdView].
  const WirdView({this.assignment, this.pending});

  /// Today's assignment, or null when it has not been created yet — or when the
  /// device is offline and only a local finish is known.
  final DailyAssignment? assignment;

  /// A finish saved locally and not yet confirmed by the server, if any.
  final PendingCompletion? pending;

  /// Whether a finish is saved locally and still waiting to sync.
  bool get pendingSync => pending != null;

  /// Whether the user counts as done for today.
  bool get isCompleted =>
      pendingSync || assignment?.status == AssignmentStatus.completed;

  /// First page of today's wird, from the server row or the local finish.
  int? get startPage => assignment?.startPage ?? pending?.startPage;

  /// Last page of today's wird, from the server row or the local finish.
  int? get endPage => assignment?.endPage ?? pending?.endPage;
}

/// Today's wird for one group: load it, finish it, undo it, and push finishes
/// that were made offline (PRD §7.4).
@riverpod
class TodayWird extends _$TodayWird {
  bool _disposed = false;

  @override
  Future<WirdView> build(String groupId) async {
    ref.onDispose(() => _disposed = true);

    final repository = ref.watch(wirdRepositoryProvider);
    final store = ref.watch(pendingWirdStoreProvider);
    final cache = ref.watch(groupDayStoreProvider);

    // A cached wird paints at once, but **only today's**: a cached row from
    // yesterday is a page range that is no longer the day's wird, and painting
    // it would be exactly the stale data the dynamic reads must never show. The
    // server answer follows and rewrites the cache either way (PRD §15.4 keeps
    // the cache for the offline case).
    final cached = cache.readAssignment(groupId);
    if (cached != null &&
        DamascusTime.dayKey(cached.assignmentDate) ==
            DamascusTime.dayKey(DateTime.now())) {
      unawaited(_refresh(groupId, repository, store, cache));
      final view = WirdView(
        assignment: cached,
        pending: store.forGroup(groupId),
      );
      _reconcileReminders(groupId, view);
      return view;
    }
    return await _load(groupId, repository, store, cache);
  }

  /// Pushes any finish made offline, then reads today from the server.
  Future<WirdView> _load(
    String groupId,
    WirdRepository repository,
    PendingWirdStore store,
    GroupDayStore cache,
  ) async {
    await _sync(groupId, repository, store);
    final pending = store.forGroup(groupId);
    try {
      final assignment = await repository.fetchToday(groupId);
      ref.read(connectivityProvider.notifier).markOnline();
      await cache.writeAssignment(groupId, assignment);
      final view = WirdView(assignment: assignment, pending: pending);
      _reconcileReminders(groupId, view);
      return view;
    } on Object {
      // Offline with a saved finish: still show it instead of an error.
      if (pending != null) {
        final view = WirdView(pending: pending);
        _reconcileReminders(groupId, view);
        return view;
      }
      rethrow;
    }
  }

  /// Refreshes in the background, keeping whatever the screen already shows.
  Future<void> _refresh(
    String groupId,
    WirdRepository repository,
    PendingWirdStore store,
    GroupDayStore cache,
  ) async {
    try {
      final view = await _load(groupId, repository, store, cache);
      if (!_disposed) state = AsyncData(view);
    } on Object {
      // Keep the cached view rather than replacing it with an error.
    }
  }

  /// Marks today's wird finished. Falls back to the local queue when offline.
  Future<void> complete() async {
    final view = state.value;
    final assignment = view?.assignment;
    if (assignment == null) return;

    final repository = ref.read(wirdRepositoryProvider);
    final store = ref.read(pendingWirdStoreProvider);
    final clientTime = DateTime.now();
    final key = _newKey();

    try {
      final updated = await repository.complete(
        assignmentId: assignment.id,
        idempotencyKey: key,
        clientTime: clientTime,
      );
      state = AsyncData(WirdView(assignment: updated));
      await ref.read(groupDayStoreProvider).writeAssignment(groupId, updated);
      await _markDay(assignment.userId, DayStatus.finished);
      // Who finished changed, and the member's own points, streak and standing
      // moved with it: one helper knows every surface (KhatwaInvalidation).
      // `includeWird: false` — the server's own row is already in state.
      KhatwaInvalidation.afterPoints(
        ref.invalidate,
        groupId: groupId,
        includeWird: false,
      );
      _remindersOnFinish(groupId);
    } on WirdException {
      // The server refused it (wrong day, not yours): surface it, never queue.
      rethrow;
    } on Object {
      // Offline or transient: keep the finish and its real time locally.
      final entry = PendingCompletion(
        assignmentId: assignment.id,
        groupId: assignment.groupId,
        idempotencyKey: key,
        clientTime: clientTime,
        startPage: assignment.startPage,
        endPage: assignment.endPage,
      );
      await store.add(entry);
      await ref
          .read(offlineSyncProvider)
          .queueCompleteWird(
            assignmentId: assignment.id,
            groupId: groupId,
            idempotencyKey: key,
            clientTime: clientTime,
          );
      state = AsyncData(WirdView(assignment: assignment, pending: entry));
      _remindersOnFinish(groupId);
    }
  }

  /// Cancels today's finish (same day only).
  Future<void> undo() async {
    final view = state.value;
    if (view == null) return;

    final pending = view.pending;
    if (pending != null) {
      await ref.read(pendingWirdStoreProvider).remove(pending.assignmentId);
      await ref
          .read(offlineSyncProvider)
          .removeQueuedCompleteWird(pending.assignmentId);
      state = AsyncData(WirdView(assignment: view.assignment));
      _remindersOnUndo(groupId);
      return;
    }

    final assignment = view.assignment;
    if (assignment == null) return;
    final clientTime = DateTime.now();
    DailyAssignment updated;
    try {
      updated = await ref
          .read(wirdRepositoryProvider)
          .undo(assignment.id, clientTime: clientTime);
    } on WirdException {
      rethrow;
    } on Object {
      // Offline undo: keep the real action timestamp, show the day open now,
      // and let the ordered background queue send it with its real day.
      await ref
          .read(offlineSyncProvider)
          .queueUndoWird(
            assignmentId: assignment.id,
            groupId: groupId,
            clientTime: clientTime,
          );
      updated = assignment.copyWith(
        status: AssignmentStatus.pending,
        completedAt: null,
      );
      state = AsyncData(WirdView(assignment: updated));
      await ref.read(groupDayStoreProvider).writeAssignment(groupId, updated);
      await _markDay(assignment.userId, DayStatus.pending);
      KhatwaInvalidation.afterPoints(
        ref.invalidate,
        groupId: groupId,
        includeWird: false,
      );
      _remindersOnUndo(groupId);
      return;
    }
    state = AsyncData(WirdView(assignment: updated));
    await ref.read(groupDayStoreProvider).writeAssignment(groupId, updated);
    await _markDay(assignment.userId, DayStatus.pending);
    // An undo moves the same surfaces back (see KhatwaInvalidation).
    KhatwaInvalidation.afterPoints(
      ref.invalidate,
      groupId: groupId,
      includeWird: false,
    );
    _remindersOnUndo(groupId);
  }

  /// Network-first reload for pull-to-refresh: the cached view is replaced as
  /// soon as the server answers, never left stale behind a cache-first open.
  Future<void> reload() async {
    final view = await _load(
      groupId,
      ref.read(wirdRepositoryProvider),
      ref.read(pendingWirdStoreProvider),
      ref.read(groupDayStoreProvider),
    );
    if (!_disposed) state = AsyncData(view);
  }

  /// Patches the cached day view so the group screen is right even before the
  /// refresh lands (PRD §15.4).
  Future<void> _markDay(String userId, DayStatus status) =>
      ref.read(groupDayStoreProvider).patchDayView(groupId, userId, status);

  /// Silences this group's afternoon and evening reminders once its wird is
  /// finished (Stage C, 4.8).
  ///
  /// Fire-and-forget and fail-soft: scheduling a local notification must never
  /// delay or fail the wird action itself.
  void _remindersOnFinish(String groupId) =>
      unawaited(ref.read(reminderServiceProvider).onWirdCompleted(groupId));

  /// Re-arms this group's reminders when a finish is undone.
  void _remindersOnUndo(String groupId) =>
      unawaited(ref.read(reminderServiceProvider).onWirdUndone(groupId));

  /// Keeps this device's reminder for today true to the day's **real** state.
  ///
  /// Fire-and-forget and fail-soft, like the hooks above. The phone cannot read
  /// the wird when a notification fires, so the day's shape has to be written
  /// down while the app holds the answer: this runs on every read of today — a
  /// cold start, a resume, a Realtime update, a finish made on **another
  /// device**, a queued finish that has only now synced — so a day-end warning
  /// can never outlive the finish it was meant to prompt.
  void _reconcileReminders(String groupId, WirdView view) => unawaited(
    ref
        .read(reminderServiceProvider)
        .reconcile(groupId, todayCompleted: view.isCompleted),
  );

  Future<void> _sync(
    String groupId,
    WirdRepository repository,
    PendingWirdStore store,
  ) async {
    final queued = store.load().where((entry) => entry.groupId == groupId);
    for (final entry in queued) {
      try {
        await repository.complete(
          assignmentId: entry.assignmentId,
          idempotencyKey: entry.idempotencyKey,
          clientTime: entry.clientTime,
        );
        await store.remove(entry.assignmentId);
      } on WirdException {
        // The server refused it for good (its day is over): drop the entry.
        await store.remove(entry.assignmentId);
      } on Object {
        // Still offline; keep it for the next attempt.
      }
    }
  }

  static String _newKey() {
    final suffix = Random().nextInt(1 << 32).toRadixString(16);
    return '${DateTime.now().microsecondsSinceEpoch}-$suffix';
  }
}

/// The caller's week in one group: the last seven Damascus days' status, pages
/// read and points (the Today screen's week strip).
///
/// Cache-first like the rest of the day surface (PRD §15.4): a cached week
/// paints at once and the server answer follows, so a cold start never opens on
/// an empty strip. Finishing or undoing changes today's dot, so [TodayWird]
/// invalidates this provider right after.
@riverpod
class WeekSummary extends _$WeekSummary {
  bool _disposed = false;

  @override
  Future<List<WeekDaySummary>> build(String groupId) async {
    ref.onDispose(() => _disposed = true);

    final repository = ref.watch(wirdRepositoryProvider);
    final cache = ref.watch(groupDayStoreProvider);

    final cached = cache.readWeekSummary(groupId);
    if (cached != null) {
      unawaited(_refresh(groupId, repository, cache));
      return cached;
    }
    return await _load(groupId, repository, cache);
  }

  /// Network-first reload for pull-to-refresh.
  Future<void> reload() async {
    final days = await _load(
      groupId,
      ref.read(wirdRepositoryProvider),
      ref.read(groupDayStoreProvider),
    );
    if (!_disposed) state = AsyncData(days);
  }

  Future<List<WeekDaySummary>> _load(
    String groupId,
    WirdRepository repository,
    GroupDayStore cache,
  ) async {
    final days = await repository.fetchWeekSummary(groupId);
    ref.read(connectivityProvider.notifier).markOnline();
    await cache.writeWeekSummary(groupId, days);
    return days;
  }

  /// Refreshes in the background, keeping whatever the screen already shows.
  Future<void> _refresh(
    String groupId,
    WirdRepository repository,
    GroupDayStore cache,
  ) async {
    try {
      final days = await _load(groupId, repository, cache);
      if (!_disposed) state = AsyncData(days);
    } on Object {
      // Keep the cached week rather than replacing it with an error.
    }
  }
}
