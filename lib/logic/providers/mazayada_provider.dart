import 'dart:async';

import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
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
  /// where the member is reading now. No page is counted yet: a page joins the
  /// session only after twenty-five continuous seconds on screen.
  Future<void> start({required String groupId, required int fromPage}) async {
    final session = MazayadaSession(
      assignmentId: assignmentId,
      groupId: groupId,
      startedAt: DateTime.now(),
      pages: const <int>[],
      firstPage: fromPage,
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
  Future<void> sawPage(int page) => markPageDwelt(page);

  /// A page that stayed on screen the full dwell while this session is open.
  /// Pages before [MazayadaSession.firstPage] are wird pages, never extras.
  Future<void> markPageDwelt(int page) async {
    final session = state;
    if (session == null) return;
    final floor = session.firstPage > 0
        ? session.firstPage
        : (session.pages.isEmpty ? 1 : session.pages.first);
    if (page < floor || page < 1 || page > 604) return;
    if (session.pages.contains(page)) return;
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
    // Clear the live state before any await: a concurrent end/exit or a page
    // dwell callback must see the session as closed immediately.
    state = null;
    await store.clearOpen(session.assignmentId);
    if (session.pages.isEmpty) {
      return (status: MazayadaEnd.nothingNew, pages: 0);
    }
    final engine = ref.read(offlineSyncProvider);
    try {
      final result = await engine.recordMazayadaSession(
        assignmentId: session.assignmentId,
        groupId: session.groupId,
        pages: session.pages,
        startedAt: session.startedAt,
        idempotencyKey: key,
      );
      if (result.queued) {
        await store.addPending(
          PendingMazayada(session: session, idempotencyKey: key),
        );
        return (status: MazayadaEnd.queued, pages: session.count);
      }
      if (result.serverValue == null) {
        return (status: MazayadaEnd.nothingNew, pages: 0);
      }
      KhatwaInvalidation.afterPoints(ref.invalidate, groupId: session.groupId);
      return (status: MazayadaEnd.saved, pages: result.serverValue!);
    } on PointsException {
      return (status: MazayadaEnd.refused, pages: 0);
    } on Object {
      await engine.queueMazayadaSession(
        assignmentId: session.assignmentId,
        groupId: session.groupId,
        pages: session.pages,
        startedAt: session.startedAt,
        idempotencyKey: key,
      );
      await store.addPending(
        PendingMazayada(session: session, idempotencyKey: key),
      );
      return (status: MazayadaEnd.queued, pages: session.count);
    }
  }
}

/// Closes any mazayada session left open on this device by a killed app.
///
/// Called once at cold start (and whenever the reader opens). The session is
/// cleared locally first, then recorded/queued with the same idempotency key
/// the normal end uses, so a restart can neither lose its pages nor count a
/// page twice. A session with no pages is simply discarded.
@riverpod
Future<int> recoverOpenMazayadaSessions(Ref ref) async {
  final store = ref.watch(mazayadaSessionStoreProvider);
  final engine = ref.watch(offlineSyncProvider);
  var recovered = 0;
  for (final session in store.readAllOpen()) {
    await store.clearOpen(session.assignmentId);
    if (!session.isToday || session.pages.isEmpty) continue;
    final key =
        '${session.assignmentId}:'
        '${session.startedAt.microsecondsSinceEpoch}';
    try {
      await engine.recordMazayadaSession(
        assignmentId: session.assignmentId,
        groupId: session.groupId,
        pages: session.pages,
        startedAt: session.startedAt,
        idempotencyKey: key,
      );
      recovered++;
    } on Object {
      // A permanent refusal drops it; a transport failure is already queued by
      // the engine's own offline path.
    }
  }
  return recovered;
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
  if (store.readPending().isNotEmpty) {
    final engine = ref.watch(offlineSyncProvider);
    await engine.syncNow();
  }
  return store.readPending().length;
}
