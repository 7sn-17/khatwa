import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/data/models/adhkar_stats.dart';
import 'package:khatwa/data/repositories/reading_activity_repository.dart';
import 'package:khatwa/features/adhkar/application/adhkar_windows.dart';
import 'package:khatwa/features/adhkar/data/adhkar_progress_store.dart';
import 'package:khatwa/logic/providers/reading_activity_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'adhkar_progress.g.dart';

/// The Adhkar progress service shared by the reading screen and the Today card.
///
/// Reads are synchronous off the app's already-loaded SharedPreferences;
/// every save notifies listeners so the Today card updates at once.
class AdhkarProgressService extends ChangeNotifier {
  /// Creates the service over an [AdhkarProgressStore].
  AdhkarProgressService(
    this._store, {
    this.onItemCompleted,
    this.onCompletionChanged,
  });

  final AdhkarProgressStore _store;

  /// Production sink that sends a completed item to the server (and queues it
  /// when offline). Null in widget tests, which keep only local progress.
  final Future<void> Function(AdhkarItemEvent event)? onItemCompleted;

  /// Called when a category's completed/not-completed state changes, so the
  /// consistency card can merge local completion immediately.
  final void Function()? onCompletionChanged;

  /// The saved progress for [day] (an anchor day) and [category].
  AdhkarCategoryProgress progressFor(DateTime day, String category) =>
      _store.load(day, category);

  /// The saved progress for a resolved window's own anchor day/category.
  AdhkarCategoryProgress progressForWindow(AdhkarWindow window) =>
      _store.load(window.anchorDay, window.progressKey);

  /// The saved adhkar text font family, or null when none was chosen yet.
  String? fontFamily() => _store.loadFontFamily();

  /// Persists the adhkar text font family and notifies listeners.
  Future<void> saveFontFamily(String family) async {
    await _store.saveFontFamily(family);
    notifyListeners();
  }

  /// Reports one completed dhikr item to the server.
  void recordItemCompleted(AdhkarItemEvent event) {
    final sink = onItemCompleted;
    if (sink == null) return;
    unawaited(sink(event));
  }

  /// Persists one category's counts for [day] and notifies listeners.
  Future<void> saveProgress({
    required DateTime day,
    required String category,
    required Map<String, int> counts,
    required int completedCount,
    required int totalCount,
  }) async {
    final before = _store.load(day, category);
    await _store.save(
      day: day,
      category: category,
      counts: counts,
      completedCount: completedCount,
      totalCount: totalCount,
    );
    notifyListeners();
    final after = _store.load(day, category);
    if (before.isCompleted != after.isCompleted) {
      onCompletionChanged?.call();
    }
  }
}

/// The app-wide Adhkar progress service, kept alive for the process.
@Riverpod(keepAlive: true)
AdhkarProgressService adhkarProgress(Ref ref) {
  final service = AdhkarProgressService(
    AdhkarProgressStore(ref.watch(sharedPreferencesProvider)),
    onItemCompleted: (event) =>
        ref.read(readingActivitySyncProvider).recordAdhkar(event),
    onCompletionChanged: () =>
        ref.read(adhkarProgressRevisionProvider.notifier).bump(),
  );
  ref.onDispose(service.dispose);
  return service;
}

/// Bumps whenever a category's local completed state changes; read by the
/// consistency stats provider so a freshly completed category appears at once.
@Riverpod(keepAlive: true)
class AdhkarProgressRevision extends _$AdhkarProgressRevision {
  @override
  int build() => 0;

  /// Signals one local completion state change.
  void bump() => state = state + 1;
}

/// Merges the server's completed-day totals with a local category completion
/// that may not have reached the server yet (offline queue or in-flight write).
///
/// The server's today flags prevent double counting; when the server has not
/// counted today yet, a locally completed category adds today (streak +1, days
/// +1). This is the single consistency projection used by the card.
AdhkarStats mergeAdhkarStatsWithLocal(
  AdhkarStats server,
  AdhkarProgressService service,
  DateTime now, {
  AdhkarWindowClock? clock,
}) {
  bool legacyLocal(String category) {
    if (category == 'after_prayer') {
      return <String>[
        'after_prayer:fajr',
        'after_prayer:dhuhr',
        'after_prayer:asr',
        'after_prayer:maghrib',
        'after_prayer:isha',
      ].any((key) => service.progressFor(now, key).isCompleted);
    }
    return service.progressFor(now, category).isCompleted;
  }

  bool local(String category) {
    if (clock == null) return legacyLocal(category);
    if (category == 'after_prayer') {
      final nightAnchor = adhkarLogicalAnchor(
        progressKey: 'sleep',
        at: clock.now(),
        timesFor: clock.timesFor,
      );
      return <String>[
        'after_prayer:fajr',
        'after_prayer:dhuhr',
        'after_prayer:asr',
        'after_prayer:maghrib',
        'after_prayer:isha',
      ].any((key) => service.progressFor(nightAnchor, key).isCompleted);
    }
    final anchor = adhkarLogicalAnchor(
      progressKey: category,
      at: clock.now(),
      timesFor: clock.timesFor,
    );
    final deviceDay = DateTime(now.year, now.month, now.day);
    return service.progressFor(anchor, category).isCompleted ||
        service.progressFor(deviceDay, category).isCompleted;
  }

  bool localPrayer(String prayerKey) {
    if (clock == null) {
      return service.progressFor(now, 'after_prayer:$prayerKey').isCompleted;
    }
    final anchor = adhkarLogicalAnchor(
      progressKey: 'after_prayer:$prayerKey',
      at: clock.now(),
      timesFor: clock.timesFor,
    );
    return service.progressFor(anchor, 'after_prayer:$prayerKey').isCompleted;
  }

  int streak(int serverStreak, bool serverToday, String category) =>
      local(category) && !serverToday ? serverStreak + 1 : serverStreak;
  int days(int serverDays, bool serverToday, String category) =>
      local(category) && !serverToday ? serverDays + 1 : serverDays;
  return AdhkarStats(
    morningStreak: streak(server.morningStreak, server.morningToday, 'morning'),
    morningDays: days(server.morningDays, server.morningToday, 'morning'),
    eveningStreak: streak(server.eveningStreak, server.eveningToday, 'evening'),
    eveningDays: days(server.eveningDays, server.eveningToday, 'evening'),
    sleepStreak: streak(server.sleepStreak, server.sleepToday, 'sleep'),
    sleepDays: days(server.sleepDays, server.sleepToday, 'sleep'),
    afterPrayerStreak: streak(
      server.afterPrayerStreak,
      server.afterPrayerToday,
      'after_prayer',
    ),
    afterPrayerDays: days(
      server.afterPrayerDays,
      server.afterPrayerToday,
      'after_prayer',
    ),
    wakingStreak: streak(server.wakingStreak, server.wakingToday, 'waking'),
    wakingDays: days(server.wakingDays, server.wakingToday, 'waking'),
    morningToday: server.morningToday || local('morning'),
    eveningToday: server.eveningToday || local('evening'),
    sleepToday: server.sleepToday || local('sleep'),
    afterPrayerToday: server.afterPrayerToday || local('after_prayer'),
    wakingToday: server.wakingToday || local('waking'),
    afterPrayerFajrToday:
        server.afterPrayerFajrToday || local('after_prayer:fajr'),
    afterPrayerDhuhrToday:
        server.afterPrayerDhuhrToday || local('after_prayer:dhuhr'),
    afterPrayerAsrToday:
        server.afterPrayerAsrToday || local('after_prayer:asr'),
    afterPrayerMaghribToday:
        server.afterPrayerMaghribToday || local('after_prayer:maghrib'),
    afterPrayerIshaToday:
        server.afterPrayerIshaToday || local('after_prayer:isha'),
  );
}
