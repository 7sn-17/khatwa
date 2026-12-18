import 'dart:async';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/adhan_player.dart';
import 'package:khatwa/features/prayer/data/adhan_scheduler.dart';
import 'package:khatwa/features/prayer/data/compass_service.dart';
import 'package:khatwa/features/prayer/data/custom_voice_store.dart';
import 'package:khatwa/features/prayer/data/location_service.dart';
import 'package:khatwa/features/prayer/data/prayer_store.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/travel_service.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'prayer_providers.g.dart';

/// The feature's local store, over the app's existing SharedPreferences.
@Riverpod(keepAlive: true)
PrayerStore prayerStore(Ref ref) =>
    RepoPrayerStore(ref.watch(sharedPreferencesProvider));

/// Exact-alarm scheduler (one plugin, one response bus).
@Riverpod(keepAlive: true)
RepoAdhanScheduler prayerScheduler(Ref ref) => RepoAdhanScheduler();

/// The real compass stream.
@Riverpod(keepAlive: true)
NativeCompassService prayerCompass(Ref ref) => NativeCompassService();

/// The adhan player; the controller owns its lifetime.
@Riverpod(keepAlive: true)
RepoAdhanPlayer prayerPlayer(Ref ref) => RepoAdhanPlayer();

/// The member's own MP3/recorded adhan voices, stored only on this phone.
@Riverpod(keepAlive: true)
CustomAdhanLibrary customAdhanLibrary(Ref ref) =>
    CustomAdhanLibrary(prefs: ref.watch(sharedPreferencesProvider));

/// WorkManager's dispatcher and the periodic travel task.
@Riverpod(keepAlive: true)
PrayerTravelService prayerTravel(Ref ref) => PrayerTravelService();

/// The download-once voice library. When a voice that is currently chosen
/// finishes downloading, the alarm window is rescheduled so the next alarm
/// uses the real adhan instead of the system fallback.
@Riverpod(keepAlive: true)
AdhanVoiceDownloads adhanVoiceDownloads(Ref ref) => AdhanVoiceDownloads(
  onStored: (voiceId) async {
    final controller = ref.read(prayerControllerProvider);
    final s = controller.settings;
    if (voiceId == s.adhanVoiceId || voiceId == s.fajrVoiceId) {
      await controller.rescheduleNow();
    }
  },
);

/// The feature's one controller.
@Riverpod(keepAlive: true)
PrayerController prayerController(Ref ref) {
  final controller = PrayerController(
    store: ref.watch(prayerStoreProvider),
    scheduler: ref.watch(prayerSchedulerProvider),
    location: const RepoLocationService(),
    compass: ref.watch(prayerCompassProvider),
    player: ref.watch(prayerPlayerProvider),
    travel: ref.watch(prayerTravelProvider),
  );
  unawaited(controller.init());
  ref.onDispose(controller.dispose);
  return controller;
}

/// Ready to draw: settings are loaded and the feature has been armed once.
///
/// The first open is what arms it (saves the defaults, schedules the alarms);
/// a member who never opens the section is never sent an adhan.
@riverpod
Future<PrayerController> prayerReady(Ref ref) async {
  await ref.watch(customAdhanLibraryProvider).load();
  final controller = ref.watch(prayerControllerProvider);
  await controller.ready;
  if (!controller.hasSavedSettings) {
    await controller.activate();
  } else {
    unawaited(controller.onAppOpen());
  }
  return controller;
}

/// Prepares the notification plugin and WorkManager once per launch, so a
/// cold start from an adhan notification can read its launch payload and the
/// travel task stays registered. It schedules nothing.
@riverpod
Future<void> prayerNotificationsBootstrap(Ref ref) async {
  await ref.watch(customAdhanLibraryProvider).load();
  PrayerWidgetService.ensureThemeListener();
  await ref.watch(prayerSchedulerProvider).init();
  await ref.watch(prayerTravelProvider).init();
}
