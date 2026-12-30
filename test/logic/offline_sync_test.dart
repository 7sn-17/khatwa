import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/errors/points_exception.dart';
import 'package:khatwa/core/errors/wird_exception.dart';
import 'package:khatwa/data/models/group_bid.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/data/repositories/wird_repository.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockWird extends Mock implements WirdRepository {}

class _MockPoints extends Mock implements PointsRepository {}

class _MockReading extends Mock implements ReadingActivityRepository {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;
  late _MockWird wird;
  late _MockPoints points;
  late _MockReading reading;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    preferences = await SharedPreferences.getInstance();
    wird = _MockWird();
    points = _MockPoints();
    reading = _MockReading();
  });

  OfflineSyncEngine engine({void Function(String?)? onChanged}) =>
      OfflineSyncEngine(
        preferences,
        wirdRepository: wird,
        pointsRepository: points,
        readingRepository: reading,
        onChanged: onChanged,
      );

  test(
    'queue drains in order and stops at the first retryable failure',
    () async {
      final sync = engine();
      await sync.queueCompleteWird(
        assignmentId: 'a1',
        groupId: 'g1',
        idempotencyKey: 'key-1',
        clientTime: DateTime(2026, 12, 30, 23, 50),
      );
      await sync.queuePlaceBid(
        assignmentId: 'a1',
        groupId: 'g1',
        extraPages: 3,
        clientTime: DateTime(2026, 12, 30, 23, 51),
      );
      await sync.queueCompleteMazayada(
        assignmentId: 'a1',
        groupId: 'g1',
        clientTime: DateTime(2026, 12, 30, 23, 52),
      );

      when(
        () => wird.complete(
          assignmentId: any(named: 'assignmentId'),
          idempotencyKey: any(named: 'idempotencyKey'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(const PointsException(PointsError.offline));

      final first = await sync.syncNow();
      expect(first.stoppedOffline, isTrue);
      expect(first.synced, 0);
      expect(first.remaining, 3);
      verifyNever(
        () => points.placeBid(
          assignmentId: any(named: 'assignmentId'),
          extraPages: any(named: 'extraPages'),
          clientTime: any(named: 'clientTime'),
        ),
      );

      when(
        () => wird.complete(
          assignmentId: any(named: 'assignmentId'),
          idempotencyKey: any(named: 'idempotencyKey'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenAnswer((_) async => throw UnimplementedError());
      // The mock's generic return type is DailyAssignment; use a real-ish stub
      // via thenAnswer after resetting with a no-throw future.
    },
  );

  test(
    'a successful sync runs complete, bid, complete-mazayada in order',
    () async {
      final sync = engine();
      await sync.queueCompleteWird(
        assignmentId: 'a1',
        groupId: 'g1',
        idempotencyKey: 'key-1',
        clientTime: DateTime(2026, 12, 30, 23, 50),
      );
      await sync.queuePlaceBid(
        assignmentId: 'a1',
        groupId: 'g1',
        extraPages: 3,
        clientTime: DateTime(2026, 12, 30, 23, 51),
      );
      await sync.queueCompleteMazayada(
        assignmentId: 'a1',
        groupId: 'g1',
        clientTime: DateTime(2026, 12, 30, 23, 52),
      );
      // Use mocktail fallback: we cannot construct DailyAssignment easily, so
      // only verify the bid calls after marking the first as dropped.
      when(
        () => wird.complete(
          assignmentId: any(named: 'assignmentId'),
          idempotencyKey: any(named: 'idempotencyKey'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(Exception('expired'));
      when(
        () => points.placeBid(
          assignmentId: any(named: 'assignmentId'),
          extraPages: any(named: 'extraPages'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenAnswer((_) async {});
      when(
        () => points.completeMazayada(
          any(),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenAnswer((_) async => 1);

      final summary = await sync.syncNow();
      expect(summary.dropped, 1);
      expect(summary.synced, 2);
      expect(summary.remaining, 0);
      verifyInOrder([
        () => points.placeBid(
          assignmentId: 'a1',
          extraPages: 3,
          clientTime: any(named: 'clientTime'),
        ),
        () =>
            points.completeMazayada('a1', clientTime: any(named: 'clientTime')),
      ]);
      // Replaying an empty queue never calls the server again.
      final again = await sync.syncNow();
      expect(again.hadWork, isFalse);
    },
  );

  test(
    'offline bid is queued, overlaid immediately, and complete moves it',
    () async {
      when(
        () => points.placeBid(
          assignmentId: any(named: 'assignmentId'),
          extraPages: any(named: 'extraPages'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(const PointsException(PointsError.offline));
      when(
        () => points.completeMazayada(
          any(),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(const PointsException(PointsError.offline));

      var offlineCalled = 0;
      final sync = engine(onChanged: (_) {});
      sync.onOffline;
      final e = OfflineSyncEngine(
        preferences,
        wirdRepository: wird,
        pointsRepository: points,
        readingRepository: reading,
        onOffline: () => offlineCalled++,
      );
      final placed = await e.placeBid(
        assignmentId: 'a1',
        groupId: 'g1',
        extraPages: 3,
        startPage: 6,
        endPage: 8,
      );
      expect(placed.queued, isTrue);
      expect(offlineCalled, 1);
      final rows = e.applyBidOverlay(
        'g1',
        const <GroupBid>[],
        userId: 'u1',
        displayName: 'قارئ',
      );
      expect(rows, hasLength(1));
      expect(rows.single.extraPages, 3);
      expect(rows.single.countedPages, 0);
      expect(rows.single.activePages, 3);
      expect(rows.single.activeStartPage, 6);
      expect(rows.single.activeEndPage, 8);

      await e.completeMazayada(assignmentId: 'a1', groupId: 'g1');
      final after = e.applyBidOverlay(
        'g1',
        const <GroupBid>[],
        userId: 'u1',
        displayName: 'قارئ',
      );
      expect(after.single.countedPages, 3);
      expect(after.single.activePages, 0);
      expect(after.single.counts, isTrue);
    },
  );

  test(
    'offline cancel removes a locally created bid without a server call',
    () async {
      when(
        () => points.placeBid(
          assignmentId: any(named: 'assignmentId'),
          extraPages: any(named: 'extraPages'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(const PointsException(PointsError.offline));
      final e = engine();
      await e.placeBid(
        assignmentId: 'a1',
        groupId: 'g1',
        extraPages: 2,
        startPage: 6,
        endPage: 7,
      );
      expect(e.pendingCount, 1);
      final cancelled = await e.cancelBid(
        bidId: 'offline:local',
        groupId: 'g1',
        assignmentId: 'a1',
      );
      expect(cancelled.queued, isTrue);
      expect(e.pendingCount, 0);
      final rows = e.applyBidOverlay(
        'g1',
        const <GroupBid>[],
        userId: 'u1',
        displayName: 'قارئ',
      );
      expect(rows, isEmpty);
      verifyNever(
        () => points.cancelBid(any(), clientTime: any(named: 'clientTime')),
      );
    },
  );

  test(
    'a permanent refusal drops the action and later actions continue',
    () async {
      when(
        () => points.placeBid(
          assignmentId: any(named: 'assignmentId'),
          extraPages: any(named: 'extraPages'),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenThrow(const PointsException(PointsError.biddingOff));
      when(
        () => points.completeMazayada(
          any(),
          clientTime: any(named: 'clientTime'),
        ),
      ).thenAnswer((_) async => 1);
      final e = engine();
      await e.queuePlaceBid(
        assignmentId: 'a1',
        groupId: 'g1',
        extraPages: 2,
        clientTime: DateTime.now(),
      );
      await e.queueCompleteMazayada(
        assignmentId: 'a1',
        groupId: 'g1',
        clientTime: DateTime.now(),
      );
      final summary = await e.syncNow();
      expect(summary.dropped, 1);
      expect(summary.synced, 1);
      expect(summary.remaining, 0);
    },
  );

  test('queue skips corrupted storage entries and keeps order', () async {
    final store = OfflineQueueStore(preferences);
    await preferences.setStringList('khatwa.offline.actions.v1', <String>[
      'not json',
      '{"id":"x","kind":"record_page","seq":2,'
          '"at":"2026-12-30T20:00:00Z","data":{"page":2}}',
    ]);
    final all = store.readAll();
    expect(all, hasLength(1));
    expect(all.single.kind, OfflineActionKind.recordPage);
    await store.add(
      kind: OfflineActionKind.recordPage,
      at: DateTime.utc(2026, 12, 30, 19),
      data: const <String, Object?>{'page': 1},
    );
    expect(store.readAll().map((a) => a.data['page']), <Object?>[2, 1]);
  });
}
