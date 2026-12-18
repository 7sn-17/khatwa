import 'dart:math' as math;
import 'dart:ui';

import 'package:khatwa/features/prayer/data/adhan_scheduler.dart';
import 'package:khatwa/features/prayer/data/location_service.dart';
import 'package:khatwa/features/prayer/data/prayer_store.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:workmanager/workmanager.dart';

/// The opt-in travel refresh: a periodic background task (WorkManager) that
/// compares the latest fix with the stored position and, only after a real
/// move, recalculates the times and reschedules every alarm — without opening
/// the app. It never runs unless the member turned «التحديث عند السفر» on and
/// granted background location.
const String prayerTravelTask = 'khatwa.prayer.travel';
const String prayerTravelUniqueName = 'khatwa-prayer-travel';
const double prayerTravelThresholdKm = 20;

/// The background entry point. Registered by [PrayerTravelService.init].
@pragma('vm:entry-point')
void prayerTravelCallbackDispatcher() {
  Workmanager().executeTask((task, inputData) async {
    try {
      WidgetsFlutterBinding.ensureInitialized();
      DartPluginRegistrant.ensureInitialized();
      tz_data.initializeTimeZones();
      final prefs = await SharedPreferences.getInstance();
      final store = RepoPrayerStore(prefs);
      final settings = await store.loadSettings();
      if (settings == null || !settings.travelAutoUpdate) return true;

      final location = const RepoLocationService();
      if (!await location.hasBackgroundPermission()) return true;
      final position = await location.currentPosition();
      if (position == null) return true;

      final movedKm = _distanceKm(
        settings.latitude,
        settings.longitude,
        position.latitude,
        position.longitude,
      );
      if (movedKm < prayerTravelThresholdKm) return true;

      settings
        ..useGps = true
        ..gpsLatitude = position.latitude
        ..gpsLongitude = position.longitude
        ..gpsLabel = position.label;
      await store.saveSettings(settings);
      final scheduler = RepoAdhanScheduler();
      await scheduler.reschedule(settings);
      return true;
    } on Object {
      // A failed background pass costs nothing; the next one retries.
      return false;
    }
  });
}

class PrayerTravelService {
  bool _initialized = false;

  /// Prepares WorkManager's callback dispatcher. Safe to call more than once.
  Future<void> init() async {
    if (_initialized) return;
    try {
      await Workmanager().initialize(prayerTravelCallbackDispatcher);
      _initialized = true;
    } on Object {
      _initialized = false;
    }
  }

  /// Registers or cancels the periodic task to match the member's settings.
  ///
  /// Background location is required for the task to be useful, so a switch
  /// that is on without "all the time" access is registered only once the
  /// permission is actually there (the travel screen explains how to grant it).
  Future<void> sync(PrayerSettings settings) async {
    await init();
    if (!_initialized) return;
    try {
      if (settings.travelAutoUpdate &&
          await const RepoLocationService().hasBackgroundPermission()) {
        await Workmanager().registerPeriodicTask(
          prayerTravelUniqueName,
          prayerTravelTask,
          frequency: const Duration(hours: 1),
          existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
        );
      } else {
        await Workmanager().cancelByUniqueName(prayerTravelUniqueName);
      }
    } on Object {
      // Fail-soft: the on-open refresh still runs.
    }
  }
}

double _distanceKm(double lat1, double lon1, double lat2, double lon2) {
  const earthKm = 6371.0;
  double rad(double degrees) => degrees * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a =
      math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return earthKm * 2 * math.asin(math.min(1, math.sqrt(a)));
}
