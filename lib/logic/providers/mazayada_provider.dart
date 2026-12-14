import 'dart:async';

import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:khatwa/logic/services/mazayada_session_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mazayada_provider.g.dart';

/// The device-local mazayada sessions (the open one, and the ones waiting to
/// sync).
@Riverpod(keepAlive: true)
MazayadaSessionStore mazayadaSessionStore(Ref ref) =>
    MazayadaSessionStore(ref.watch(sharedPreferencesProvider));

/// How a session ended.
enum MazayadaEnd {
  /// Recorded on the server, with the pages the reader really showed.
  saved,

  /// Kept on the device: there was no connection, or the wird's own finish is
  /// still queued ahead of it. It lands when there is one.
  queued,

  /// Nothing beyond the wird was read, so there was no session to record.
  nothingNew,

  /// The server refused it and it can never succeed today (the group's mazayada
  /// switch, a day that has ended): the member is told, and nothing is stored.
  refused,

  /// There was no session.
  none,
}

/// The open mazayada session of one assignment, and the two things that end it.
///
/// This is **one provider for both surfaces**: the reader starts and ends it,
/// and Today reads the same state, so the two can never disagree about
/// whether a mazayada is running — the single-source rule the wird's own
/// state follows.
///
/// A session is reading *after* the wird: the pages it counts are the ones the
/// reader showed beyond the wird's own, and the server keeps only the ones
/// nobody has counted yet (above the member's pointer), so a page can never be
/// paid for twice.
@riverpod
class MazayadaSessionController extends _$MazayadaSessionController {
  @override
  MazayadaSession? build(String assignmentId) {
    return ref.watch(mazayadaSessionStoreProvider).readOpen(assignmentId);
  }

  /// Begins a session, at [fromPage] — the first page after the wird, which is
  /// where the member is reading now.
  Future<void> start({required String groupId, required int fromPage}) async {
    final session = MazayadaSession(
      assignmentId: assignmentId,
      groupId: groupId,
      startedAt: DateTime.now(),
      pages: <int>[fromPage],
    );
    await ref.read(mazayadaSessionStoreProvider).writeOpen(session);
    state = session;
  }

  /// A page the reader has shown while the session is open. Written to the
  /// device as it happens, so an interrupted session is recovered — and never
  /// recorded twice (a page is a set entry, not a count).
  ///
  /// Only the page **after** the one already reached counts: extra reading is
  /// read in order, so a jump adds nothing (the server rejects a page set with
  /// holes for the same reason). A jump is not reading.
  Future<void> sawPage(int page) async {
    final session = state;
    if (session == null || session.pages.isEmpty) return;
    if (session.pages.contains(page)) return;
    final reached = session.pages.reduce((a, b) => a > b ? a : b);
    if (page != reached + 1) return;
    final next = session.withPage(page);
    state = next;
    await ref.read(mazayadaSessionStoreProvider).writeOpen(next);
  }

  /// Ends the session: records it, or keeps it on the device to sync.
  ///
  /// The key is made once, here, from the session's own identity — so the write
  /// and any retry of it are the same session to the server, and a second press
  /// can never make a second one.
  Future<({MazayadaEnd status, int pages})> end() async {
    final session = state;
    if (session == null) return (status: MazayadaEnd.none, pages: 0);
    final store = ref.read(mazayadaSessionStoreProvider);
    final key =
        '${session.assignmentId}:'
        '${session.startedAt.microsecondsSinceEpoch}';
    await store.clearOpen(session.assignmentId);
    state = null;
    try {
      final recorded = await ref
          .read(pointsRepositoryProvider)
          .recordMazayada(
            assignmentId: session.assignmentId,
            pages: session.pages,
            startedAt: session.startedAt,
            idempotencyKey: key,
          );
      KhatwaInvalidation.afterPoints(ref.invalidate, groupId: session.groupId);
      if (recorded == null) {
        return (status: MazayadaEnd.nothingNew, pages: 0);
      }
      return (status: MazayadaEnd.saved, pages: recorded);
    } on Object catch (error) {
      final retryable =
          error is PointsException &&
          (error.error == PointsError.offline ||
              error.error == PointsError.finishWirdFirst);
      if (error is PointsException && !retryable) {
        // A refusal that can never succeed today: nothing to record.
        return (status: MazayadaEnd.refused, pages: 0);
      }
      // Offline, a dropped socket, or the wird's own finish still queued ahead
      // of it: the session is kept, with its key, and lands later.
      await store.addPending(
        PendingMazayada(session: session, idempotencyKey: key),
      );
      return (status: MazayadaEnd.queued, pages: session.count);
    }
  }
}

/// Pushes the sessions that ended without the server answering.
///
/// Watched by the surfaces that can afford the request (the reader, and Today
/// after a pull-to-refresh), so a session read while offline lands as soon as
/// there is a connection — the promise the wird's own offline finish makes.
/// Answers how many are still waiting.
@riverpod
Future<int> pendingMazayada(Ref ref) async {
  final store = ref.watch(mazayadaSessionStoreProvider);
  final repository = ref.watch(pointsRepositoryProvider);
  final queued = store.readPending();
  final waiting = <PendingMazayada>[];
  for (final entry in queued) {
    try {
      await repository.recordMazayada(
        assignmentId: entry.session.assignmentId,
        pages: entry.session.pages,
        startedAt: entry.session.startedAt,
        idempotencyKey: entry.idempotencyKey,
      );
      KhatwaInvalidation.afterPoints(
        ref.invalidate,
        groupId: entry.session.groupId,
      );
    } on PointsException catch (error) {
      // Offline, or the wird's own finish has not landed yet: keep it and try
      // again next time. Anything else can never succeed, so it goes.
      if (error.error == PointsError.offline ||
          error.error == PointsError.finishWirdFirst) {
        waiting.add(entry);
      }
    } on Object {
      waiting.add(entry);
    }
  }
  if (waiting.length != queued.length) {
    await store.writePending(waiting);
  }
  return waiting.length;
}
