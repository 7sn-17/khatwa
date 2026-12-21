import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';
import 'package:khatwa/features/prayer/data/travel_service.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';

/// Holds settings + tracking, recomputes times, and asks the scheduler to
/// reschedule on every change.
///
/// `now` is the **location's** wall clock: in city mode the device instant is
/// converted to the selected city's zone, so the next prayer and its countdown
/// remain right while travelling and across DST. The calculation itself stays
/// the approved pure engine.
class PrayerController extends ChangeNotifier {
  PrayerController({
    PrayerStore? store,
    AdhanScheduler? scheduler,
    LocationService? location,
    this.travel,
    Stream<void>? timeZoneChanges,
  }) : store = store ?? InMemoryPrayerStore(),
       scheduler = scheduler ?? InMemoryAdhanScheduler(),
       location = location ?? InMemoryLocationService(),
       _timeZoneChanges = timeZoneChanges ?? PrayerDevice.timeZoneChanges;

  final PrayerStore store;
  final AdhanScheduler scheduler;
  final LocationService location;
  final PrayerTravelService? travel;
  final Stream<void> _timeZoneChanges;

  PrayerSettings settings = PrayerSettings();
  Map<String, Map<Prayer, DateTime>> tracking = {};
  Timer? _ticker;
  StreamSubscription<void>? _timeZoneSub;
  DateTime now = DateTime.now();
  double? _lastFreshLatitude;
  double? _lastFreshLongitude;
  final Map<String, PrayerTimes> _timesCache = <String, PrayerTimes>{};

  Future<void>? _initFuture;
  bool _hadSavedSettings = false;

  /// Whether the member has ever saved prayer settings on this device.
  ///
  /// No prayer notification is scheduled for a member who never opened the
  /// section: the
  /// default settings exist in memory, but nothing is armed until the feature
  /// is actually used (the first open calls [activate]).
  bool get hasSavedSettings => _hadSavedSettings;

  /// The first load, once. Entry points await this before drawing.
  Future<void> init() => _initFuture ??= _initialize();

  Future<void> get ready => _initFuture ?? init();

  Future<void> _initialize() async {
    initializePrayerTimeZones();
    final saved = await store.loadSettings();
    if (saved != null) settings = saved;
    _hadSavedSettings = saved != null;
    _timesCache.clear();
    now = prayerWallNow(settings);
    tracking = await store.loadTracking();
    try {
      _timeZoneSub = _timeZoneChanges.listen(
        (_) => unawaited(rescheduleNow()),
        onError: (Object _) {},
      );
    } on Object {
      // No platform channel in a test/preview: the background task covers it.
    }
    notifyListeners();
  }

  /// Arms the feature the first time the member opens it: saves the defaults,
  /// schedules the alarms and registers the travel task (if opted in).
  Future<void> activate() async {
    if (_hadSavedSettings) return;
    await _changed();
  }

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _ensureTicker();
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  /// The one-second clock runs only while a screen is listening; a controller
  /// kept alive for the notifications must not wake the CPU all day. The
  /// prayer screen also pauses it while the app is in the background.
  void _ensureTicker() {
    if (_ticker != null) return;
    now = prayerWallNow(settings);
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      now = prayerWallNow(settings);
      notifyListeners();
    });
  }

  /// Stops the one-second clock when the app is not in front; [resumeTicker]
  /// restarts it only if a screen is still listening.
  void pauseTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  /// Restarts the clock after [pauseTicker] when the app returns to front.
  void resumeTicker() {
    if (hasListeners) _ensureTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    unawaited(_timeZoneSub?.cancel());
    super.dispose();
  }

  PrayerTimes timesFor(DateTime date) {
    final key = '${date.year}-${date.month}-${date.day}';
    final cached = _timesCache[key];
    if (cached != null) return cached;
    final computed = calculatePrayerTimes(
      date: date,
      latitude: settings.latitude,
      longitude: settings.longitude,
      utcOffsetHours: utcOffsetHoursForSettings(settings, date),
      method: settings.method,
      madhab: settings.madhab,
      adjustments: settings.adjustments,
      highLatitudeRule: settings.highLatitudeRule,
      isRamadan: isRamadanDate(date),
    );
    if (_timesCache.length >= 6) _timesCache.clear();
    _timesCache[key] = computed;
    return computed;
  }

  PrayerTimes get today => timesFor(DateTime(now.year, now.month, now.day));

  PrayerTimes get tomorrow =>
      timesFor(DateTime(now.year, now.month, now.day + 1));

  PrayerTimes get yesterday =>
      timesFor(DateTime(now.year, now.month, now.day - 1));

  /// Next prayer (may be tomorrow's Fajr) and the current period start.
  ({Prayer prayer, DateTime time, DateTime periodStart}) get next {
    final t = today;
    final p = t.nextAfter(now);
    if (p != null) {
      final idx = Prayer.values.indexOf(p);
      final start = idx == 0
          ? yesterday[Prayer.isha]
          : t[Prayer.values[idx - 1]];
      return (prayer: p, time: t[p], periodStart: start);
    }
    return (
      prayer: Prayer.fajr,
      time: tomorrow[Prayer.fajr],
      periodStart: t[Prayer.isha],
    );
  }

  /// Hero period by current prayer period.
  String get heroAsset {
    final t = today;
    if (now.isBefore(t[Prayer.sunrise])) return 'assets/prayer/hero_dawn.jpg';
    if (now.isBefore(t[Prayer.asr])) return 'assets/prayer/hero_day.jpg';
    if (now.isBefore(t[Prayer.isha])) return 'assets/prayer/hero_sunset.jpg';
    return 'assets/prayer/hero_night.jpg';
  }

  Future<void> _changed({bool reschedule = true}) async {
    _timesCache.clear();
    now = prayerWallNow(settings);
    _hadSavedSettings = true;
    await store.saveSettings(settings);
    if (reschedule) await scheduler.reschedule(settings);
    await travel?.sync(settings);
    await PrayerWidgetService.sync(settings);
    notifyListeners();
  }

  /// The once-per-open refresh: rolls the alarm window forward, and in GPS mode
  /// quietly updates the fix (a failed fix keeps the last one). Travel change
  /// while the app is closed is the opt-in background task's job.
  /// Recomputes the wall clock and reschedules the whole alarm window. Used
  /// by the native timezone/clock receiver and after a voice finishes
  /// downloading (so the next alarm switches off the fallback sound).
  Future<void> rescheduleNow() async {
    if (!_hadSavedSettings) return;
    _timesCache.clear();
    now = prayerWallNow(settings);
    await scheduler.reschedule(settings);
    await PrayerWidgetService.sync(settings);
    notifyListeners();
  }

  Future<void> onAppOpen() async {
    if (!_hadSavedSettings) return;
    if (settings.useGps && await location.hasPermission()) {
      final position = await location.currentPosition();
      if (position != null) {
        final moved = _distanceKm(
          settings.latitude,
          settings.longitude,
          position.latitude,
          position.longitude,
        );
        final labelChanged = position.label != settings.gpsLabel;
        _lastFreshLatitude = position.latitude;
        _lastFreshLongitude = position.longitude;
        if (moved > 1 || labelChanged) {
          settings
            ..gpsLatitude = position.latitude
            ..gpsLongitude = position.longitude
            ..gpsLabel = position.label;
          await _changed();
          return;
        }
      }
    }
    await scheduler.reschedule(settings);
    await travel?.sync(settings);
    await PrayerWidgetService.sync(settings);
    notifyListeners();
  }

  Future<void> selectCity(City city) async {
    settings.city = city;
    settings.useGps = false;
    if (!settings.methodOverridden) settings.method = city.defaultMethod;
    if (!settings.adjustmentsCustomised) {
      settings.adjustments = PrayerSettings.defaultAdjustmentsFor(
        city.countryIso,
      );
    }
    await _changed();
  }

  /// Requests the permission only here (the prayer section's rationale or the
  /// location screen). A refusal returns false and the caller offers the manual
  /// city search — never a silent wrong time.
  Future<bool> useGps() async {
    if (!await location.hasPermission() &&
        !await location.requestPermission()) {
      return false;
    }
    final position = await location.currentPosition();
    if (position == null) return false;
    settings
      ..useGps = true
      ..gpsLatitude = position.latitude
      ..gpsLongitude = position.longitude
      ..gpsLabel = position.label;
    _lastFreshLatitude = position.latitude;
    _lastFreshLongitude = position.longitude;
    await _changed();
    return true;
  }

  /// Whether the one-time GPS rationale was already shown on this device.
  Future<bool> gpsPromptSeen() => store.loadGpsPromptSeen();

  Future<void> markGpsPromptSeen() => store.saveGpsPromptSeen();

  /// Whether the combined first-run permissions flow was already shown.
  Future<bool> permissionsPromptSeen() => store.loadPermissionsPromptSeen();
  Future<void> markPermissionsPromptSeen() => store.savePermissionsPromptSeen();

  Future<void> setMethod(
    CalculationMethod method, {
    bool overridden = true,
  }) async {
    settings.method = method;
    settings.methodOverridden = overridden;
    await _changed();
  }

  Future<void> setMadhab(AsrMadhab madhab) async {
    settings.madhab = madhab;
    await _changed();
  }

  Future<void> setAdjustment(Prayer prayer, int minutes) async {
    settings.adjustments = {...settings.adjustments, prayer: minutes};
    settings.adjustmentsCustomised = true;
    await _changed();
  }

  Future<void> setBell(Prayer prayer, bool enabled) async {
    settings.bellEnabled = {...settings.bellEnabled, prayer: enabled};
    settings.notifyModes = {
      ...settings.notifyModes,
      prayer: enabled ? PrayerNotifyMode.notification : PrayerNotifyMode.silent,
    };
    await _changed();
  }

  /// The two-way per-prayer notification mode: تنبيه / بدون.
  Future<void> setNotifyMode(Prayer prayer, PrayerNotifyMode mode) async {
    settings.notifyModes = {...settings.notifyModes, prayer: mode};
    settings.bellEnabled = {
      ...settings.bellEnabled,
      prayer: mode != PrayerNotifyMode.silent,
    };
    // The icon changes at once; persistence and rescheduling follow.
    notifyListeners();
    await _changed();
  }

  /// Turns the separate iqama-time notification on or off, rescheduling the
  /// alarm window so existing scheduled iqama alerts are cancelled.
  Future<void> setIqamaAlertsEnabled(bool enabled) async {
    settings.iqamaAlertsEnabled = enabled;
    await _changed();
  }

  /// The app-determined iqama delay for [prayer] (fixed offsets, not a user
  /// setting; 0 for sunrise).
  int iqamaMinutesFor(Prayer prayer) => settings.iqamaMinutesFor(prayer);

  /// The instant the iqama starts for the current day's [prayer]; null only
  /// for sunrise, which has no iqama.
  DateTime? iqamaTimeFor(Prayer prayer) {
    final minutes = iqamaMinutesFor(prayer);
    if (minutes <= 0) return null;
    return today[prayer].add(Duration(minutes: minutes));
  }

  Future<void> update(
    void Function(PrayerSettings s) mutate, {
    bool reschedule = true,
  }) async {
    mutate(settings);
    await _changed(reschedule: reschedule);
  }

  // --- Tracking (صلاتي) -----------------------------------------------------
  static String dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Map<Prayer, DateTime> prayedOn(DateTime date) =>
      tracking[dateKey(date)] ?? const {};

  Future<void> togglePrayed(Prayer prayer, {DateTime? date}) async {
    final d = date ?? now;
    final key = dateKey(d);
    final day = {...?tracking[key]};
    if (day.containsKey(prayer)) {
      day.remove(prayer);
    } else {
      day[prayer] = now;
    }
    tracking = {...tracking, key: day};
    await store.saveTracking(tracking);
    notifyListeners();
  }

  /// Consecutive days (ending today or yesterday) with all five prayed.
  int get streak {
    var count = 0;
    var d = DateTime(now.year, now.month, now.day);
    if (prayedOn(d).length < 5) d = d.subtract(const Duration(days: 1));
    while (prayedOn(d).length >= 5) {
      count++;
      d = d.subtract(const Duration(days: 1));
    }
    return count;
  }

  double? get freshLatitude => _lastFreshLatitude;
  double? get freshLongitude => _lastFreshLongitude;

  static double _distanceKm(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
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
}
