import 'dart:async';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/prayer/data/travel_service.dart';
import 'package:khatwa/logic/providers/connectivity_provider.dart';
import 'package:khatwa/logic/providers/invalidation.dart';
import 'package:khatwa/logic/services/offline_background.dart';
import 'package:khatwa/logic/services/offline_sync_service.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:workmanager/workmanager.dart';

part 'offline_provider.g.dart';

/// The durable ordered offline queue.
@Riverpod(keepAlive: true)
OfflineQueueStore offlineQueueStore(Ref ref) =>
    OfflineQueueStore(ref.watch(sharedPreferencesProvider));

/// Bumped after every queued/synced/dropped offline action so overlay-aware
/// providers (group bids, pending badge) rebuild immediately.
@Riverpod(keepAlive: true)
class OfflineRevision extends _$OfflineRevision {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

/// Best-effort WorkManager scheduling: one background periodic task only while
/// the queue has actions; cancelled as soon as it is empty (battery friendly).
@Riverpod(keepAlive: true)
OfflineWorkScheduler offlineWorkScheduler(Ref ref) => OfflineWorkScheduler();

class OfflineWorkScheduler {
  bool _initialized = false;
  bool _lastScheduled = false;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      await Workmanager().initialize(prayerTravelCallbackDispatcher);
      _initialized = true;
    } on Object {
      // Widget tests/no plugin: scheduling is optional; foreground sync works.
    }
  }

  Future<void> syncSchedule(int pending) async {
    await initialize();
    if (!_initialized) return;
    final shouldRun = pending > 0;
    if (shouldRun == _lastScheduled) return;
    try {
      if (shouldRun) {
        await Workmanager().registerPeriodicTask(
          offlineSyncUniqueName,
          offlineSyncTask,
          frequency: const Duration(minutes: 15),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      } else {
        await Workmanager().cancelByUniqueName(offlineSyncUniqueName);
      }
      _lastScheduled = shouldRun;
    } on Object {
      // Fail-soft; the next launch/resume retries.
    }
  }
}

/// The one offline-aware repository facade used by all screens/providers.
@Riverpod(keepAlive: true)
OfflineSyncEngine offlineSync(Ref ref) {
  return OfflineSyncEngine(
    ref.watch(sharedPreferencesProvider),
    onChanged: (groupId) {
      ref.read(connectivityProvider.notifier).markOnline();
      ref.read(offlineRevisionProvider.notifier).bump();
      KhatwaInvalidation.afterPoints(ref.invalidate, groupId: groupId);
      unawaited(
        ref
            .read(offlineWorkSchedulerProvider)
            .syncSchedule(ref.read(offlineSyncProvider).pendingCount),
      );
    },
    onOffline: () => ref.read(connectivityProvider.notifier).markOffline(),
  );
}

/// Pending offline actions count (drives small "saved, will sync" notices).
@Riverpod(keepAlive: true)
int offlinePendingCount(Ref ref) {
  ref.watch(offlineRevisionProvider);
  try {
    return ref.watch(offlineQueueStoreProvider).pendingCount;
  } on Object {
    return 0;
  }
}

/// Prepares the shared WorkManager dispatcher and drains anything left from a
/// previous launch. Safe to call more than once.
@Riverpod(keepAlive: true)
Future<void> offlineBootstrap(Ref ref) async {
  await ref.read(offlineWorkSchedulerProvider).initialize();
  final engine = ref.read(offlineSyncProvider);
  final pending = engine.pendingCount;
  if (pending > 0) {
    await ref.read(offlineWorkSchedulerProvider).syncSchedule(pending);
  }
  if (pending > 0) {
    await engine.syncNow();
    ref.read(offlineRevisionProvider.notifier).bump();
    KhatwaInvalidation.afterReconnect(ref.invalidate);
    await ref
        .read(offlineWorkSchedulerProvider)
        .syncSchedule(engine.pendingCount);
  }
}
