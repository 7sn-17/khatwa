/// Interfaces for the prayer feature's native services and the plain data
/// models the UI shares with them.
///
/// The real implementations live beside this file (`prayer_store.dart`,
/// `location_service.dart`, `adhan_scheduler.dart`, `adhan_player.dart`); the
/// in-memory defaults below let the feature and its tests run standalone.
library;

import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';

enum PrayerNotifyMode { adhan, notification, silent }

extension PrayerNotifyModeAr on PrayerNotifyMode {
  String get arabic => switch (this) {
    PrayerNotifyMode.adhan => 'أذان',
    PrayerNotifyMode.notification => 'تنبيه',
    PrayerNotifyMode.silent => 'بدون',
  };
}

/// One adhan recording: downloaded once to the device, never bundled in the
/// APK. The recording lives on the app's free mirrors (jsDelivr, Statically,
/// GitHub raw), tried in that order.
class AdhanVoice {
  const AdhanVoice({
    required this.id,
    required this.arabicName,
    required this.fileName,
    required this.mirrors,
    this.isFajrSpecial = false,
    this.bytes,
    this.credit,
    this.license,
    this.isCustom = false,
    this.localPath,
  });

  final String id;
  final String arabicName;
  final bool isFajrSpecial;

  /// File name under the repository's hosting directory, e.g. `makkah.ogg`.
  final String fileName;

  /// Mirror URLs for [fileName], in preference order.
  final List<String> mirrors;

  /// Expected download size in bytes (from the source catalogue).
  final int? bytes;

  /// Creator/credit and licence wording, shown in About.
  final String? credit;
  final String? license;

  /// A member's own MP3 or in-app recording, stored only on this device.
  final bool isCustom;
  final String? localPath;

  bool get isDownloadable => !isCustom && mirrors.isNotEmpty;
}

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
    this.adhanVoiceId = 'makkah',
    this.fajrVoiceId = 'fajr',
    this.adhanVolume = 0.8,
    this.preAdhanReminderMinutes = 0,
    this.iqamaReminderMinutes = 0,
    Map<Prayer, int>? iqamaMinutes,
    this.fajrSpecialAlarm = true,
    this.fridayReminder = true,
    this.vibration = true,
    this.fullScreenAdhan = true,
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
           {for (final p in obligatoryPrayers) p: PrayerNotifyMode.adhan},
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
  /// Default for Syria/Lebanon MWL: Dhuhr +1, Maghrib +2 (owner-verified
  /// precaution minutes). Reset to country defaults on city change unless
  /// [adjustmentsCustomised].
  Map<Prayer, int> adjustments;
  bool adjustmentsCustomised;
  HighLatitudeRule highLatitudeRule;
  Map<Prayer, PrayerNotifyMode> notifyModes;
  Map<Prayer, bool> bellEnabled;
  String adhanVoiceId;
  String fajrVoiceId;
  double adhanVolume;
  int preAdhanReminderMinutes;
  int iqamaReminderMinutes;

  /// Per-prayer iqama delay in minutes after the adhan. A prayer without an
  /// entry has no iqama configured (0), so the widget never invents one.
  Map<Prayer, int> iqamaMinutes;

  int iqamaMinutesFor(Prayer prayer) => iqamaMinutes[prayer] ?? 0;
  bool fajrSpecialAlarm;
  bool fridayReminder;
  bool vibration;
  bool fullScreenAdhan;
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

/// Compass heading stream: clockwise degrees from true north, smoothed, or
/// `null` when the device has no sensor. [accuracyDegrees] is a rough angular
/// error used only for the calibration hint.
abstract class CompassService {
  Stream<double?> get headingDegrees;
  Stream<double> get accuracyDegrees;

  /// Gives the compass the current coordinates for true-north correction.
  Future<void> setLocation(double latitude, double longitude);

  Future<void> dispose();
}

/// Exact-alarm scheduling for adhan/notifications: at least seven days ahead,
/// rolled forward on every open, rescheduled on any settings change, and
/// restored after reboot/app update by the notification plugin's receivers.
abstract class AdhanScheduler {
  Future<void> init();
  Future<void> reschedule(PrayerSettings settings);
  Future<void> cancelAll();
  Future<void> snooze(
    Prayer prayer, {
    int minutes = 5,
    PrayerSettings? settings,
  });
  Future<bool> exactAlarmPermitted();
  Future<void> requestExactAlarmPermission();
  Future<bool> notificationsPermitted();
  Future<void> requestNotificationPermission();
  Future<bool> batteryExemptionGranted();
  Future<void> requestBatteryExemption();

  /// Whether Android allows the full-screen adhan intent (Android 14+ asks
  /// the member to grant it from a dedicated settings screen).
  Future<bool> fullScreenIntentPermitted() async => false;
  Future<void> requestFullScreenIntentPermission() async {}
}

/// Adhan audio playback: downloaded-once voices through `just_audio` (whose
/// background service keeps playing with the screen off), with Android's own
/// alarm sound as the fallback until a voice is stored.
abstract class AdhanPlayer {
  Future<void> playPreview(String voiceId, double volume);

  /// Plays a just-recorded file for preview before it is saved.
  Future<void> playPreviewFile(String path, double volume);

  /// Whether the shared player is currently producing sound (used by the
  /// voice screen to mirror the media notification's play/pause state).
  Stream<bool> get previewPlaying;

  /// A clean, user-facing warning when a custom recording is missing or
  /// corrupt and the system alarm sound took over instead of silence.
  Stream<String> get warnings;
  Future<void> playAdhan({
    required String voiceId,
    required double volume,
    bool vibrate = true,
  });
  Future<void> stop();
  Future<void> dispose();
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

  /// Whether the gentle second full-screen-permission reminder was shown.
  Future<bool> loadFullScreenRetrySeen();
  Future<void> saveFullScreenRetrySeen();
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

class InMemoryCompassService implements CompassService {
  @override
  Stream<double?> get headingDegrees => Stream.value(null);
  @override
  Stream<double> get accuracyDegrees => Stream.value(0);
  @override
  Future<void> setLocation(double latitude, double longitude) async {}
  @override
  Future<void> dispose() async {}
}

class InMemoryAdhanScheduler implements AdhanScheduler {
  @override
  Future<void> init() async {}
  @override
  Future<void> reschedule(PrayerSettings settings) async {}
  @override
  Future<void> cancelAll() async {}
  @override
  Future<void> snooze(
    Prayer prayer, {
    int minutes = 5,
    PrayerSettings? settings,
  }) async {}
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
  @override
  Future<bool> fullScreenIntentPermitted() async => false;
  @override
  Future<void> requestFullScreenIntentPermission() async {}
}

class InMemoryAdhanPlayer implements AdhanPlayer {
  @override
  Stream<bool> get previewPlaying => const Stream<bool>.empty();
  @override
  Stream<String> get warnings => const Stream<String>.empty();
  @override
  Future<void> playPreview(String voiceId, double volume) async {}
  @override
  Future<void> playPreviewFile(String path, double volume) async {}
  @override
  Future<void> playAdhan({
    required String voiceId,
    required double volume,
    bool vibrate = true,
  }) async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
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
  bool _fullScreenRetrySeen = false;
  @override
  Future<bool> loadPermissionsPromptSeen() async => _permissionsPromptSeen;
  @override
  Future<void> savePermissionsPromptSeen() async =>
      _permissionsPromptSeen = true;
  @override
  Future<bool> loadFullScreenRetrySeen() async => _fullScreenRetrySeen;
  @override
  Future<void> saveFullScreenRetrySeen() async => _fullScreenRetrySeen = true;
}
