import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/data/repositories/points_repository.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_progress.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/logic/providers/points_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'progress is saved per day and per category and starts fresh daily',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final store = AdhkarProgressStore(prefs);
      final day = DateTime(2026, 12, 20);
      final nextDay = DateTime(2026, 12, 21);

      await store.save(
        day: day,
        category: 'morning',
        counts: <String, int>{'a': 2, 'b': 1},
        completedCount: 2,
        totalCount: 2,
      );
      final morning = store.load(day, 'morning');
      expect(morning.counts, <String, int>{'a': 2, 'b': 1});
      expect(morning.completedCount, 2);
      expect(morning.totalCount, 2);
      expect(morning.isCompleted, isTrue);

      // Another category on the same day is untouched and fresh.
      final evening = store.load(day, 'evening');
      expect(evening.counts, isEmpty);
      expect(evening.completedCount, 0);
      expect(evening.totalCount, 0);
      expect(evening.isCompleted, isFalse);

      // The next day starts fresh, even for a category completed yesterday.
      final tomorrowMorning = store.load(nextDay, 'morning');
      expect(tomorrowMorning.counts, isEmpty);
      expect(tomorrowMorning.isCompleted, isFalse);

      await store.save(
        day: day,
        category: 'evening',
        counts: <String, int>{'x': 1},
        completedCount: 1,
        totalCount: 3,
      );
      expect(store.load(day, 'morning').isCompleted, isTrue);
      expect(store.load(day, 'evening').completedCount, 1);
      expect(store.load(day, 'evening').totalCount, 3);
    },
  );

  test('corrupt stored data falls back to empty instead of throwing', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'khatwa.adhkar.progress.v1.2026-12-20': 'not-json',
    });
    final prefs = await SharedPreferences.getInstance();
    final store = AdhkarProgressStore(prefs);
    final progress = store.load(DateTime(2026, 12, 20), 'morning');
    expect(progress.counts, isEmpty);
    expect(progress.isCompleted, isFalse);
  });

  test('service notifies listeners after a save', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    final service = AdhkarProgressService(AdhkarProgressStore(prefs));
    var notifications = 0;
    service.addListener(() => notifications++);
    final day = DateTime(2026, 12, 20);
    await service.saveProgress(
      day: day,
      category: 'morning',
      counts: <String, int>{'a': 1},
      completedCount: 1,
      totalCount: 2,
    );
    expect(notifications, 1);
    expect(service.progressFor(day, 'morning').completedCount, 1);
    service.dispose();
  });

  test('day keys use the Damascus day, not the device timezone', () async {
    // 22:30 UTC on Dec 31 is 01:30 on Jan 1 in Damascus (UTC+3).
    final instant = DateTime.utc(2026, 12, 31, 22, 30);
    expect(AdhkarProgressStore.dayKey(instant), '2027-01-01');
  });

  test(
    'local morning completion fills the consistency card until synced',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final service = AdhkarProgressService(AdhkarProgressStore(prefs));
      final now = DateTime.now();
      await service.saveProgress(
        day: now,
        category: 'morning',
        counts: <String, int>{'all': 29},
        completedCount: 29,
        totalCount: 29,
      );
      final merged = mergeAdhkarStatsWithLocal(AdhkarStats.empty, service, now);
      expect(merged.morningStreak, 1);
      expect(merged.morningDays, 1);
      expect(merged.morningToday, isTrue);
      expect(merged.eveningDays, 0);
      // Once the server has counted today, the overlay never double counts.
      const serverDone = AdhkarStats(
        morningStreak: 1,
        morningDays: 1,
        eveningStreak: 0,
        eveningDays: 0,
        morningToday: true,
      );
      final after = mergeAdhkarStatsWithLocal(serverDone, service, now);
      expect(after.morningStreak, 1);
      expect(after.morningDays, 1);
      service.dispose();
    },
  );

  test('service reports completion changes once', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    var changes = 0;
    final service = AdhkarProgressService(
      AdhkarProgressStore(prefs),
      onCompletionChanged: () => changes++,
    );
    final now = DateTime.now();
    await service.saveProgress(
      day: now,
      category: 'evening',
      counts: <String, int>{'a': 1},
      completedCount: 14,
      totalCount: 30,
    );
    expect(changes, 0);
    await service.saveProgress(
      day: now,
      category: 'evening',
      counts: <String, int>{'a': 30},
      completedCount: 30,
      totalCount: 30,
    );
    expect(changes, 1);
    await service.saveProgress(
      day: now,
      category: 'evening',
      counts: <String, int>{'a': 30},
      completedCount: 30,
      totalCount: 30,
    );
    expect(changes, 1);
    service.dispose();
  });

  test('AdhkarItemEvent round-trips its category and timestamps', () {
    final at = DateTime.utc(2026, 12, 31, 8);
    final event = AdhkarItemEvent(
      category: 'morning',
      itemId: 'athkari-m-00',
      repeat: 1,
      totalItems: 29,
      startedAt: at,
      completedAt: at,
    );
    final decoded = AdhkarItemEvent.fromJson(event.toJson());
    expect(decoded.category, 'morning');
    expect(decoded.itemId, 'athkari-m-00');
    expect(decoded.totalItems, 29);
    expect(decoded.completedAt, at);
  });

  test(
    'morning completion is reflected in the shared stats immediately',
    () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          pointsRepositoryProvider.overrideWithValue(_ZeroAdhkarPoints()),
        ],
      );
      addTearDown(container.dispose);
      final service = container.read(adhkarProgressProvider);
      await service.saveProgress(
        day: DateTime.now(),
        category: 'morning',
        counts: <String, int>{'done': 29},
        completedCount: 29,
        totalCount: 29,
      );
      final stats = await container.read(myAdhkarStatsProvider.future);
      expect(stats.morningStreak, 1);
      expect(stats.morningDays, 1);
      expect(stats.morningToday, isTrue);
    },
  );
}

class _ZeroAdhkarPoints extends PointsRepository {
  @override
  Future<AdhkarStats> fetchMyAdhkarStats() async => AdhkarStats.empty;
}
