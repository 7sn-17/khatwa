import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/logic/services/mazayada_session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A mazayada session, as the device holds it while it is open: the pages it
/// has seen (once each), the day it belongs to, and the queue that keeps a
/// session read offline until it lands.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;
  late MazayadaSessionStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    store = MazayadaSessionStore(preferences);
  });

  MazayadaSession session({
    List<int> pages = const <int>[9],
    DateTime? startedAt,
  }) => MazayadaSession(
    assignmentId: 'a1',
    groupId: 'g1',
    startedAt: startedAt ?? DateTime.now(),
    pages: pages,
  );

  group('the session', () {
    test('counts a page once, however often it is read', () {
      final opened = session();
      final again = opened.withPage(10).withPage(9).withPage(10).withPage(8);
      expect(again.pages, <int>[8, 9, 10]);
      expect(again.count, 3);
    });

    test('round-trips through storage', () {
      final original = session(pages: const <int>[3, 4, 5]);
      final restored = MazayadaSession.fromJson(original.toJson());
      expect(restored.assignmentId, 'a1');
      expect(restored.groupId, 'g1');
      expect(restored.pages, <int>[3, 4, 5]);
      expect(restored.startedAt, original.startedAt);
    });

    test('belongs to the day it began', () {
      expect(session().isToday, isTrue);
      expect(
        session(startedAt: DateTime.now().subtract(const Duration(days: 2)))
            .isToday,
        isFalse,
      );
    });
  });

  group('the store', () {
    test('holds one open session at a time', () async {
      await store.writeOpen(session(pages: const <int>[9, 10]));
      expect(store.readOpen()!.pages, <int>[9, 10]);
      await store.clearOpen();
      expect(store.readOpen(), isNull);
    });

    test('drops a session from a day that has ended', () async {
      await store.writeOpen(
        session(startedAt: DateTime.now().subtract(const Duration(days: 1))),
      );
      expect(store.readOpen(), isNull);
      // …and it is gone from storage, not just ignored.
      expect(preferences.getString('mazayada_open_session'), isNull);
    });

    test('a corrupted open session is dropped, not fatal', () async {
      await preferences.setString('mazayada_open_session', 'not json');
      expect(store.readOpen(), isNull);
    });

    test('queues finished sessions and keeps their keys', () async {
      final first = PendingMazayada(
        session: session(pages: const <int>[9, 10]),
        idempotencyKey: 'a1:1',
      );
      final second = PendingMazayada(
        session: session(pages: const <int>[11]),
        idempotencyKey: 'a1:2',
      );
      await store.addPending(first);
      await store.addPending(second);
      expect(store.readPending().map((e) => e.idempotencyKey), <String>[
        'a1:1',
        'a1:2',
      ]);

      // The ones that landed are written back; the rest stay.
      await store.writePending(<PendingMazayada>[second]);
      final waiting = store.readPending();
      expect(waiting, hasLength(1));
      expect(waiting.single.idempotencyKey, 'a1:2');
      expect(waiting.single.session.pages, <int>[11]);
    });

    test('one corrupted queued entry does not wedge the queue', () async {
      await store.addPending(
        PendingMazayada(session: session(), idempotencyKey: 'a1:1'),
      );
      await preferences.setStringList('mazayada_pending_sessions', <String>[
        'nonsense',
        jsonEncode(
          PendingMazayada(
            session: session(pages: const <int>[4]),
            idempotencyKey: 'a1:9',
          ).toJson(),
        ),
      ]);
      final waiting = store.readPending();
      expect(waiting, hasLength(1));
      expect(waiting.single.idempotencyKey, 'a1:9');
    });
  });
}
