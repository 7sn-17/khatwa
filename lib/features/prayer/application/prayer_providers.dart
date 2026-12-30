import 'dart:async';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/adhan_scheduler.dart';
import 'package:khatwa/features/prayer/data/location_service.dart';
import 'package:khatwa/features/prayer/data/prayer_store.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/travel_service.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/logic/providers/offline_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'prayer_providers.g.dart';

/// The feature's local store, over the app's existing SharedPreferences.
@Riverpod(keepAlive: true)
PrayerStore prayerStore(Ref ref) =>
    RepoPrayerStore(ref.watch(sharedPreferencesProvider));

/// Exact-alarm scheduler (one plugin, one response bus).
@Riverpod(keepAlive: true)
RepoAdhanScheduler prayerScheduler(Ref ref) => RepoAdhanScheduler();

/// WorkManager's dispatcher and the periodic travel task.
@Riverpod(keepAlive: true)
PrayerTravelService prayerTravel(Ref ref) => PrayerTravelService();

/// The feature's one controller.
@Riverpod(keepAlive: true)
PrayerController prayerController(Ref ref) {
  final controller = PrayerController(
    store: ref.watch(prayerStoreProvider),
    scheduler: ref.watch(prayerSchedulerProvider),
    location: const RepoLocationService(),
    travel: ref.watch(prayerTravelProvider),
  );
  unawaited(controller.init());
  ref.onDispose(controller.dispose);
  return controller;
}

/// Ready to draw: settings are loaded and the feature has been armed once.
///
/// The first open is what arms it (saves the defaults, schedules the
/// notifications); a member who never opens the section is never notified.
@riverpod
Future<PrayerController> prayerReady(Ref ref) async {
  final controller = ref.watch(prayerControllerProvider);
  await controller.ready;
  // Arming notifications / rescheduling / syncing widgets must never hold the
  // screen blank: the times render from local settings immediately, and a
  // slow or failed native service is retried by the next open.
  if (!controller.hasSavedSettings) {
    unawaited(_bestEffort(controller.activate()));
  } else {
    unawaited(_bestEffort(controller.onAppOpen()));
  }
  return controller;
}

Future<void> _bestEffort(Future<void> future) async {
  try {
    await future;
  } on Object {
    // A failed background service never hides the prayer screen.
  }
}

/// Prepares the notification plugin and WorkManager once per launch, so a
/// cold start from a prayer notification can read its launch payload and the
/// travel task stays registered. It schedules nothing.
@riverpod
Future<void> prayerNotificationsBootstrap(Ref ref) async {
  PrayerWidgetService.ensureThemeListener();
  final scheduler = ref.watch(prayerSchedulerProvider);
  await scheduler.init();
  await ref.watch(prayerTravelProvider).init();
  await ref.read(offlineBootstrapProvider.future);
  // A member who already saved settings has prayer alarms armed on this
  // device. Re-arm them on the fresh heads-up channel at launch too, so an
  // existing install does not wait for the next visit to the prayer screen.
  final saved = await ref.watch(prayerStoreProvider).loadSettings();
  if (saved != null) {
    await scheduler.reschedule(saved);
  }
}
