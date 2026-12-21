/// Interfaces for the prayer feature's native services and the plain data
/// models the UI shares with them.
///
/// The real implementations live beside this file (`prayer_store.dart`,
/// `location_service.dart`, `adhan_scheduler.dart`); the in-memory defaults
/// below let the feature and its tests run standalone.
library;

import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';

/// The only two per-prayer notification states: a regular notification tone,
/// or nothing. The call to prayer (adhan audio) is not part of the app.
enum PrayerNotifyMode { notification, silent }

extension PrayerNotifyModeAr on PrayerNotifyMode {
  String get arabic => switch (this) {
    PrayerNotifyMode.notification => 'تنبيه',
    PrayerNotifyMode.silent => 'بدون',
  };
}

/// The icon-only tap toggle beside each prayer time:
/// تنبيه ↔ بدون.
PrayerNotifyMode nextPrayerNotifyMode(PrayerNotifyMode mode) => switch (mode) {
  PrayerNotifyMode.notification => PrayerNotifyMode.silent,
  PrayerNotifyMode.silent => PrayerNotifyMode.notification,
};

/// All user settings for the prayer feature. Plain data; persistence is
/// behind [PrayerStore].
class PrayerSettings {
  PrayerSettings({
    City? city,
    this.useGps = false,
    this.gpsLatitude,
    this.gpsLongitude,
    this.gpsLabel,
    CalculationMethod? method,
    this.methodOverridden = false,
    this.madhab = AsrMadhab.majority,
    Map<Prayer, int>? adjustments,
    this.adjustmentsCustomised = false,
    this.highLatitudeRule = HighLatitudeRule.angleBased,
    Map<Prayer, PrayerNotifyMode>? notifyModes,
    Map<Prayer, bool>? bellEnabled,
    this.preAdhanReminderMinutes = 0,
    this.iqamaReminderMinutes = 0,
    Map<Prayer, int>? iqamaMinutes,
    this.iqamaAlertsEnabled = true,
    this.fridayReminder = true,
    this.silentDuringPrayer = false,
    this.silentDurationMinutes = 30,
    this.travelAutoUpdate = false,
    this.customFajrAngle = 18,
    this.customIshaAngle = 17,
  }) : city = city ?? popularCities.first,
       method = method ?? (city ?? popularCities.first).defaultMethod,
       adjustments = adjustments ?? const {Prayer.dhuhr: 1, Prayer.maghrib: 2},
       iqamaMinutes = iqamaMinutes ?? const <Prayer, int>{},
       notifyModes =
           notifyModes ??
           {
             for (final p in obligatoryPrayers)
               p: PrayerNotifyMode.notification,
           },
       bellEnabled =
           bellEnabled ??
           {for (final p in Prayer.values) p: p != Prayer.sunrise};

  City city;
  bool useGps;
  double? gpsLatitude;
  double? gpsLongitude;
  String? gpsLabel;
  CalculationMethod method;
  bool methodOverridden;
  AsrMadhab madhab;

  /// User per-prayer minute adjustments (on top of method offsets).
  Map<Prayer, int> adjustments;
  bool adjustmentsCustomised;
  HighLatitudeRule highLatitudeRule;
  Map<Prayer, PrayerNotifyMode> notifyModes;
  Map<Prayer, bool> bellEnabled;
  int preAdhanReminderMinutes;

  /// Legacy user-configured iqama values, kept only so settings written by
  /// older versions still load and round-trip. Iqama is determined by the
  /// app now (see [appIqamaMinutes]); these no longer drive any behaviour.
  int iqamaReminderMinutes;
  Map<Prayer, int> iqamaMinutes;

  /// Whether the separate notification at the iqama time is scheduled.
  /// Turning it off cancels only iqama-time occurrences; adhan, pre-prayer and
  /// Friday alerts, and the widgets' own iqama counters, are unaffected.
  bool iqamaAlertsEnabled;

  /// The app-determined iqama delay after the adhan, in minutes, per prayer.
  /// Fixed for every member — not a user setting. Sunrise has no iqama.
  static const Map<Prayer, int> appIqamaMinutes = {
    Prayer.fajr: 20,
    Prayer.dhuhr: 15,
    Prayer.asr: 15,
    Prayer.maghrib: 10,
    Prayer.isha: 15,
  };

  /// Minutes from the adhan to the iqama for [prayer] (0 for sunrise),
  /// always the app-fixed offset regardless of any legacy stored value.
  int iqamaMinutesFor(Prayer prayer) => appIqamaMinutes[prayer] ?? 0;
  bool fridayReminder;
  bool silentDuringPrayer;
  int silentDurationMinutes;
  bool travelAutoUpdate;
  double customFajrAngle;
  double customIshaAngle;

  double get latitude =>
      useGps && gpsLatitude != null ? gpsLatitude! : city.latitude;
  double get longitude =>
      useGps && gpsLongitude != null ? gpsLongitude! : city.longitude;

  /// Standard offset of the city. Kept for display/tests; the controller
  /// resolves the DST-correct offset for each date through the IANA zone.
  double get utcOffsetHours => city.utcOffsetHours;

  String get locationLabel =>
      useGps && gpsLabel != null ? gpsLabel! : city.displayName;

  static Map<Prayer, int> defaultAdjustmentsFor(String countryIso) =>
      (countryIso == 'SY' || countryIso == 'LB')
      ? const {Prayer.dhuhr: 1, Prayer.maghrib: 2}
      : const {};
}

// ---------------------------------------------------------------------------
// Native-service interfaces (real implementations in the sibling files)
// ---------------------------------------------------------------------------

/// GPS + permission flow. The permission is requested only from the prayer
/// section; a refusal falls back to the manual city search. The display label
/// is resolved on-device from the bundled city list, so coordinates never
/// leave the phone.
abstract class LocationService {
  Future<bool> hasPermission();
  Future<bool> requestPermission();
  Future<bool> hasBackgroundPermission();

  /// Opens the system screen where "all the time" location can be granted.
  Future<void> openAppSettings();

  Future<({double latitude, double longitude, String? label})?>
  currentPosition();
}

/// Exact-alarm scheduling for regular prayer notifications: at least seven
/// days ahead, rolled forward on every open, rescheduled on any settings
/// change, and restored after reboot/app update by the notification plugin's
/// receivers. Notifications use the ordinary system notification tone.
abstract class AdhanScheduler {
  Future<void> init();
  Future<void> reschedule(PrayerSettings settings);
  Future<void> cancelAll();
  Future<bool> exactAlarmPermitted();
  Future<void> requestExactAlarmPermission();
  Future<bool> notificationsPermitted();
  Future<void> requestNotificationPermission();
  Future<bool> batteryExemptionGranted();
  Future<void> requestBatteryExemption();
}

/// Local persistence for settings and صلاتي tracking. Local only — no Supabase
/// table, no network call, no server cost.
abstract class PrayerStore {
  Future<PrayerSettings?> loadSettings();
  Future<void> saveSettings(PrayerSettings settings);

  /// Tracking: dateKey 'yyyy-MM-dd' -> prayed prayers with mark times.
  Future<Map<String, Map<Prayer, DateTime>>> loadTracking();
  Future<void> saveTracking(Map<String, Map<Prayer, DateTime>> tracking);

  /// Whether the first-open GPS explanation has already been shown.
  Future<bool> loadGpsPromptSeen();
  Future<void> saveGpsPromptSeen();

  /// Whether the prayer section's combined permissions flow has been shown.
  Future<bool> loadPermissionsPromptSeen();
  Future<void> savePermissionsPromptSeen();
}

// ---------------------------------------------------------------------------
// In-memory defaults so the feature previews and tests run standalone
// ---------------------------------------------------------------------------

class InMemoryLocationService implements LocationService {
  @override
  Future<bool> hasPermission() async => false;
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<bool> hasBackgroundPermission() async => false;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<({double latitude, double longitude, String? label})?>
  currentPosition() async => null;
}

class InMemoryAdhanScheduler implements AdhanScheduler {
  @override
  Future<void> init() async {}
  @override
  Future<void> reschedule(PrayerSettings settings) async {}
  @override
  Future<void> cancelAll() async {}
  @override
  Future<bool> exactAlarmPermitted() async => false;
  @override
  Future<void> requestExactAlarmPermission() async {}
  @override
  Future<bool> notificationsPermitted() async => false;
  @override
  Future<void> requestNotificationPermission() async {}
  @override
  Future<bool> batteryExemptionGranted() async => false;
  @override
  Future<void> requestBatteryExemption() async {}
}

class InMemoryPrayerStore implements PrayerStore {
  PrayerSettings? _settings;
  Map<String, Map<Prayer, DateTime>> _tracking = {};
  bool _gpsPromptSeen = false;
  @override
  Future<PrayerSettings?> loadSettings() async => _settings;
  @override
  Future<void> saveSettings(PrayerSettings settings) async =>
      _settings = settings;
  @override
  Future<Map<String, Map<Prayer, DateTime>>> loadTracking() async => _tracking;
  @override
  Future<void> saveTracking(
    Map<String, Map<Prayer, DateTime>> tracking,
  ) async => _tracking = tracking;
  @override
  Future<bool> loadGpsPromptSeen() async => _gpsPromptSeen;
  @override
  Future<void> saveGpsPromptSeen() async => _gpsPromptSeen = true;
  bool _permissionsPromptSeen = false;
  @override
  Future<bool> loadPermissionsPromptSeen() async => _permissionsPromptSeen;
  @override
  Future<void> savePermissionsPromptSeen() async =>
      _permissionsPromptSeen = true;
}
