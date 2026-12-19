import 'dart:convert';

import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/cities.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Repo-consistent local persistence for the prayer feature.
///
/// Uses the app's existing [SharedPreferences] store under its own versioned
/// keys: settings, صلاتي tracking, and the one-time GPS rationale flag. Local
/// only — no Supabase table, no query, no server cost.
class RepoPrayerStore implements PrayerStore {
  RepoPrayerStore(this._prefs);

  final SharedPreferences _prefs;

  static const String settingsKey = 'khatwa.prayer.settings.v1';
  static const String trackingKey = 'khatwa.prayer.tracking.v1';
  static const String gpsPromptKey = 'khatwa.prayer.gps_prompt_seen.v1';
  static const String permissionsPromptKey =
      'khatwa.prayer.permissions_prompt_seen.v1';
  static const String fullScreenRetryKey =
      'khatwa.prayer.fullscreen_retry_seen.v1';

  /// The tracking key for a date (`yyyy-MM-dd`), exposed for tests and for
  /// callers that need the same day boundary the controller writes.
  static String trackingKeyFor(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  /// Keep at most this many tracking days (a little over a year).
  static const int maxTrackingDays = 400;

  @override
  Future<PrayerSettings?> loadSettings() async {
    final raw = _prefs.getString(settingsKey);
    if (raw == null) return null;
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _settingsFromJson(map);
    } on Object {
      // A corrupt blob must never block the prayer screen: fall back to the
      // default settings (Maarrat Misrin, MWL, Dhuhr +1 / Maghrib +2).
      return null;
    }
  }

  @override
  Future<void> saveSettings(PrayerSettings settings) async {
    await _prefs.setString(settingsKey, jsonEncode(_settingsToJson(settings)));
  }

  @override
  Future<Map<String, Map<Prayer, DateTime>>> loadTracking() async {
    final raw = _prefs.getString(trackingKey);
    if (raw == null) return {};
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final out = <String, Map<Prayer, DateTime>>{};
      decoded.forEach((day, value) {
        final prayers = value as Map<String, dynamic>;
        final one = <Prayer, DateTime>{};
        prayers.forEach((name, iso) {
          final prayer = _prayerFromName(name);
          final at = DateTime.tryParse(iso.toString());
          if (prayer != null && at != null) one[prayer] = at;
        });
        if (one.isNotEmpty) out[day] = one;
      });
      return out;
    } on Object {
      return {};
    }
  }

  @override
  Future<void> saveTracking(Map<String, Map<Prayer, DateTime>> tracking) async {
    // Bound the history: the tracker only needs a year of streak context.
    final keys = tracking.keys.toList()..sort();
    final kept = keys.length <= maxTrackingDays
        ? keys
        : keys.sublist(keys.length - maxTrackingDays);
    final encoded = <String, Map<String, String>>{
      for (final day in kept)
        day: {
          for (final e in tracking[day]!.entries)
            e.key.name: e.value.toIso8601String(),
        },
    };
    await _prefs.setString(trackingKey, jsonEncode(encoded));
  }

  @override
  Future<bool> loadGpsPromptSeen() async =>
      _prefs.getBool(gpsPromptKey) ?? false;

  @override
  Future<void> saveGpsPromptSeen() async {
    await _prefs.setBool(gpsPromptKey, true);
  }

  @override
  Future<bool> loadPermissionsPromptSeen() async =>
      _prefs.getBool(permissionsPromptKey) ?? false;

  @override
  Future<void> savePermissionsPromptSeen() async {
    await _prefs.setBool(permissionsPromptKey, true);
  }

  @override
  Future<bool> loadFullScreenRetrySeen() async =>
      _prefs.getBool(fullScreenRetryKey) ?? false;

  @override
  Future<void> saveFullScreenRetrySeen() async {
    await _prefs.setBool(fullScreenRetryKey, true);
  }

  // --- JSON mapping ---------------------------------------------------------

  static Map<String, dynamic> _settingsToJson(PrayerSettings s) => {
    'cityName': s.city.nameAr,
    'cityCountry': s.city.countryIso,
    'useGps': s.useGps,
    'gpsLatitude': s.gpsLatitude,
    'gpsLongitude': s.gpsLongitude,
    'gpsLabel': s.gpsLabel,
    'methodId': s.method.id,
    'methodOverridden': s.methodOverridden,
    'madhab': s.madhab.name,
    'adjustments': {for (final e in s.adjustments.entries) e.key.name: e.value},
    'adjustmentsCustomised': s.adjustmentsCustomised,
    'highLatitudeRule': s.highLatitudeRule.name,
    'notifyModes': {
      for (final e in s.notifyModes.entries) e.key.name: e.value.name,
    },
    'bellEnabled': {for (final e in s.bellEnabled.entries) e.key.name: e.value},
    'adhanVoiceId': s.adhanVoiceId,
    'fajrVoiceId': s.fajrVoiceId,
    'adhanVolume': s.adhanVolume,
    'preAdhanReminderMinutes': s.preAdhanReminderMinutes,
    'iqamaReminderMinutes': s.iqamaReminderMinutes,
    'iqamaMinutes': {
      for (final e in s.iqamaMinutes.entries) e.key.name: e.value,
    },
    'fajrSpecialAlarm': s.fajrSpecialAlarm,
    'fridayReminder': s.fridayReminder,
    'vibration': s.vibration,
    'fullScreenAdhan': s.fullScreenAdhan,
    'silentDuringPrayer': s.silentDuringPrayer,
    'silentDurationMinutes': s.silentDurationMinutes,
    'travelAutoUpdate': s.travelAutoUpdate,
    'customFajrAngle': s.customFajrAngle,
    'customIshaAngle': s.customIshaAngle,
  };

  static PrayerSettings _settingsFromJson(Map<String, dynamic> m) {
    final city =
        cityByKey(
          (m['cityName'] ?? '').toString(),
          (m['cityCountry'] ?? '').toString(),
        ) ??
        popularCities.first;
    final customFajr = _double(m['customFajrAngle'], 18);
    final customIsha = _double(m['customIshaAngle'], 17);
    final methodId = (m['methodId'] ?? Methods.mwl.id).toString();
    final method = methodId == 'custom'
        ? Methods.custom(customFajr, customIsha)
        : _methodById(methodId);
    final settings = PrayerSettings(
      city: city,
      useGps: _bool(m['useGps'], false),
      gpsLatitude: _doubleOrNull(m['gpsLatitude']),
      gpsLongitude: _doubleOrNull(m['gpsLongitude']),
      gpsLabel: m['gpsLabel']?.toString(),
      method: method,
      methodOverridden: _bool(m['methodOverridden'], false),
      madhab: _enumByName(AsrMadhab.values, m['madhab'], AsrMadhab.majority),
      adjustments: m['adjustments'] is Map ? _intMap(m['adjustments']) : null,
      adjustmentsCustomised: _bool(m['adjustmentsCustomised'], false),
      highLatitudeRule: _enumByName(
        HighLatitudeRule.values,
        m['highLatitudeRule'],
        HighLatitudeRule.angleBased,
      ),
      notifyModes: m['notifyModes'] is Map
          ? _notifyModeMap(m['notifyModes'])
          : null,
      bellEnabled: m['bellEnabled'] is Map ? _boolMap(m['bellEnabled']) : null,
      adhanVoiceId: (m['adhanVoiceId'] ?? 'makkah').toString(),
      fajrVoiceId: (m['fajrVoiceId'] ?? 'fajr').toString(),
      adhanVolume: _double(m['adhanVolume'], 0.8),
      preAdhanReminderMinutes: _int(m['preAdhanReminderMinutes'], 0),
      iqamaReminderMinutes: _int(m['iqamaReminderMinutes'], 0),
      iqamaMinutes: m['iqamaMinutes'] is Map
          ? _intMap(m['iqamaMinutes'])
          : null,
      fajrSpecialAlarm: _bool(m['fajrSpecialAlarm'], true),
      fridayReminder: _bool(m['fridayReminder'], true),
      vibration: _bool(m['vibration'], true),
      fullScreenAdhan: _bool(m['fullScreenAdhan'], true),
      silentDuringPrayer: _bool(m['silentDuringPrayer'], false),
      silentDurationMinutes: _int(m['silentDurationMinutes'], 30),
      travelAutoUpdate: _bool(m['travelAutoUpdate'], false),
      customFajrAngle: customFajr,
      customIshaAngle: customIsha,
    );
    // A stored custom method keeps its own angles; the constructor above
    // already stored the method object.
    return settings;
  }

  static CalculationMethod _methodById(String id) {
    for (final m in Methods.all) {
      if (m.id == id) return m;
    }
    return Methods.mwl;
  }

  static Prayer? _prayerFromName(String name) {
    for (final p in Prayer.values) {
      if (p.name == name) return p;
    }
    return null;
  }

  static Map<Prayer, int> _intMap(Object? raw) {
    if (raw is! Map) return const {};
    final out = <Prayer, int>{};
    raw.forEach((key, value) {
      final p = _prayerFromName(key.toString());
      if (p != null && value is num) out[p] = value.round();
    });
    return out;
  }

  static Map<Prayer, bool> _boolMap(Object? raw) {
    if (raw is! Map) return const {};
    final out = <Prayer, bool>{};
    raw.forEach((key, value) {
      final p = _prayerFromName(key.toString());
      if (p != null && value is bool) out[p] = value;
    });
    return out;
  }

  static Map<Prayer, PrayerNotifyMode> _notifyModeMap(Object? raw) {
    if (raw is! Map) return const {};
    final out = <Prayer, PrayerNotifyMode>{};
    raw.forEach((key, value) {
      final p = _prayerFromName(key.toString());
      final mode = _enumByName(
        PrayerNotifyMode.values,
        value,
        PrayerNotifyMode.adhan,
      );
      if (p != null) out[p] = mode;
    });
    return out;
  }

  static T _enumByName<T extends Enum>(
    List<T> values,
    Object? raw,
    T fallback,
  ) {
    for (final v in values) {
      if (v.name == raw.toString()) return v;
    }
    return fallback;
  }

  static bool _bool(Object? raw, bool fallback) => raw is bool ? raw : fallback;

  static int _int(Object? raw, int fallback) =>
      raw is num ? raw.round() : fallback;

  static double _double(Object? raw, double fallback) =>
      raw is num ? raw.toDouble() : fallback;

  static double? _doubleOrNull(Object? raw) =>
      raw is num ? raw.toDouble() : null;
}
