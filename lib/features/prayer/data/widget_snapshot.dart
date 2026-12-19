import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/prayer_device.dart';
import 'package:khatwa/features/prayer/data/prayer_store.dart';
import 'package:khatwa/features/prayer/data/services.dart';
import 'package:khatwa/features/prayer/data/time_zone.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The gateways' visual families. Native widget providers use the same keys.
enum PrayerWidgetFamily { circular, minimal, gridImage, grid, list }

extension PrayerWidgetFamilyKey on PrayerWidgetFamily {
  String get key => switch (this) {
    PrayerWidgetFamily.circular => 'circular',
    PrayerWidgetFamily.minimal => 'minimal',
    PrayerWidgetFamily.gridImage => 'gridImage',
    PrayerWidgetFamily.grid => 'grid',
    PrayerWidgetFamily.list => 'list',
  };
  String get arabic => switch (this) {
    PrayerWidgetFamily.circular => 'دائرة الصلاة',
    PrayerWidgetFamily.minimal => 'الصلاة القادمة',
    PrayerWidgetFamily.gridImage => 'شبكة بالصور',
    PrayerWidgetFamily.grid => 'شبكة أنيقة',
    PrayerWidgetFamily.list => 'قائمة اليوم',
  };
}

enum PrayerWidgetSize { small, medium, large }

extension PrayerWidgetSizeKey on PrayerWidgetSize {
  String get key => name;
  String get arabic => switch (this) {
    PrayerWidgetSize.small => 'صغير',
    PrayerWidgetSize.medium => 'متوسط',
    PrayerWidgetSize.large => 'كبير',
  };
}

/// Member-tunable appearance for the widgets. Saved with the snapshot so a
/// provider draw and the gallery preview can never disagree.
class PrayerWidgetConfig {
  const PrayerWidgetConfig({
    this.family = PrayerWidgetFamily.circular,
    this.size = PrayerWidgetSize.medium,
    this.ringColor = 0xFF0E5A4F,
    this.backgroundColor = 0xFFFFFFFF,
    this.opacity = 0.92,
  });

  factory PrayerWidgetConfig.fromJson(Map<String, dynamic> map) {
    var family = PrayerWidgetFamily.circular;
    for (final f in PrayerWidgetFamily.values) {
      if (f.key == map['family']) family = f;
    }
    var size = PrayerWidgetSize.medium;
    for (final s in PrayerWidgetSize.values) {
      if (s.key == map['size']) size = s;
    }
    return PrayerWidgetConfig(
      family: family,
      size: size,
      ringColor: (map['ringColor'] as num?)?.toInt() ?? 0xFF0E5A4F,
      backgroundColor: (map['backgroundColor'] as num?)?.toInt() ?? 0xFFFFFFFF,
      opacity: ((map['opacity'] as num?)?.toDouble() ?? 0.92).clamp(0.35, 1.0),
    );
  }

  final PrayerWidgetFamily family;
  final PrayerWidgetSize size;
  final int ringColor;
  final int backgroundColor;
  final double opacity;

  PrayerWidgetConfig copyWith({
    PrayerWidgetFamily? family,
    PrayerWidgetSize? size,
    int? ringColor,
    int? backgroundColor,
    double? opacity,
  }) => PrayerWidgetConfig(
    family: family ?? this.family,
    size: size ?? this.size,
    ringColor: ringColor ?? this.ringColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    opacity: opacity ?? this.opacity,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'family': family.key,
    'size': size.key,
    'ringColor': ringColor,
    'backgroundColor': backgroundColor,
    'opacity': opacity,
  };
}

/// Writes a compact, self-contained 31-day prayer schedule to
/// SharedPreferences. Native widgets read this file directly (they do not run
/// Dart), so times always come from the app's own engine, adjustments, method
/// and location — never a second native calculation.
abstract final class PrayerWidgetService {
  const PrayerWidgetService._();

  static const String snapshotKey = 'khatwa.prayer.widget.snapshot.v1';
  static const String configKey = 'khatwa.prayer.widget.config.v1';
  static const String configsKey = 'khatwa.prayer.widget.configs.v1';
  static bool _themeListenerInstalled = false;

  static Future<SharedPreferences?> _prefs() async {
    try {
      return await SharedPreferences.getInstance();
    } on Object {
      return null;
    }
  }

  static Future<PrayerWidgetConfig> loadConfig() async =>
      await loadSavedConfig() ?? const PrayerWidgetConfig();

  /// Null when the member has never customised a widget.
  static Future<PrayerWidgetConfig?> loadSavedConfig() async {
    final prefs = await _prefs();
    final raw = prefs?.getString(configKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      return PrayerWidgetConfig.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } on Object {
      return null;
    }
  }

  static Future<void> saveConfig(PrayerWidgetConfig config) async {
    final prefs = await _prefs();
    try {
      await prefs?.setString(configKey, jsonEncode(config.toJson()));
      await updateAndSync();
    } on Object {
      // Fail-soft: the gallery still previews the current choice.
    }
  }

  /// Saves appearance for one placed widget id only; other placed widgets
  /// keep their own saved configuration.
  static Future<bool> saveConfigForWidget(
    int widgetId,
    PrayerWidgetConfig config,
  ) async {
    final ok = await PrayerDevice.setWidgetConfig(
      widgetId,
      jsonEncode(config.toJson()),
    );
    if (ok) {
      final prefs = await _prefs();
      try {
        final raw = prefs?.getString(configsKey);
        final map = raw == null || raw.isEmpty
            ? <String, Object?>{}
            : Map<String, Object?>.from(jsonDecode(raw) as Map);
        map['$widgetId'] = config.toJson();
        await prefs?.setString(configsKey, jsonEncode(map));
      } on Object {
        // Native storage is authoritative; the Dart mirror is best-effort.
      }
    }
    return ok;
  }

  static bool _isDark(SharedPreferences? prefs) {
    final mode = prefs?.getString('theme_mode');
    if (mode == 'dark') return true;
    if (mode == 'light') return false;
    try {
      return PlatformDispatcher.instance.platformBrightness.name == 'dark';
    } on Object {
      return false;
    }
  }

  static Future<void> sync(PrayerSettings settings) async {
    final prefs = await _prefs();
    if (prefs == null) return;
    try {
      final config = await loadConfig();
      final snapshot = buildSnapshot(
        settings: settings,
        now: prayerWallNow(settings),
        dark: _isDark(prefs),
        config: config,
      );
      await prefs.setString(snapshotKey, jsonEncode(snapshot));
      await PrayerDevice.updateWidgets();
    } on Object {
      // Widgets keep their last correct snapshot and recover on the next sync.
    }
  }

  /// Rebuilds from the saved prayer settings (used after a theme switch or a
  /// gallery customisation).
  static Future<void> updateAndSync() async {
    final prefs = await _prefs();
    if (prefs == null) return;
    try {
      final settings = await RepoPrayerStore(prefs).loadSettings();
      if (settings == null) return;
      await sync(settings);
    } on Object {
      // Fail-soft.
    }
  }

  /// Wires the app's one theme notifier so a day/night switch redraws the
  /// widgets without opening the prayer section.
  static void ensureThemeListener() {
    if (_themeListenerInstalled) return;
    _themeListenerInstalled = true;
    khatwaThemeNotifier.addListener(() {
      unawaited(updateAndSync());
    });
  }

  /// Pure snapshot builder (tested directly; native reads this JSON).
  static Map<String, Object?> buildSnapshot({
    required PrayerSettings settings,
    required DateTime now,
    required bool dark,
    required PrayerWidgetConfig config,
  }) {
    final today = DateTime(now.year, now.month, now.day);
    final days = <Map<String, Object?>>[];
    for (var offset = 0; offset <= 31; offset++) {
      final date = DateTime(today.year, today.month, today.day + offset);
      final offsetHours = utcOffsetHoursForSettings(settings, date);
      final times = calculatePrayerTimes(
        date: date,
        latitude: settings.latitude,
        longitude: settings.longitude,
        utcOffsetHours: offsetHours,
        method: settings.method,
        madhab: settings.madhab,
        adjustments: settings.adjustments,
        highLatitudeRule: settings.highLatitudeRule,
        isRamadan: isRamadanDate(date),
      );
      days.add(<String, Object?>{
        'date': RepoPrayerStore.trackingKeyFor(date),
        'times': <String, Map<String, Object?>>{
          for (final p in obligatoryPrayers)
            p.name: <String, Object?>{
              'ms': _epochMs(times[p], offsetHours),
              'iqamaMinutes': settings.iqamaMinutesFor(p),
              'time': _formatTimeAr(times[p]),
            },
        },
      });
    }
    final todayTimes = calculatePrayerTimes(
      date: today,
      latitude: settings.latitude,
      longitude: settings.longitude,
      utcOffsetHours: utcOffsetHoursForSettings(settings, today),
      method: settings.method,
      madhab: settings.madhab,
      adjustments: settings.adjustments,
      highLatitudeRule: settings.highLatitudeRule,
      isRamadan: isRamadanDate(today),
    );
    final hero = now.isBefore(todayTimes[Prayer.sunrise])
        ? 'dawn'
        : now.isBefore(todayTimes[Prayer.asr])
        ? 'day'
        : now.isBefore(todayTimes[Prayer.isha])
        ? 'sunset'
        : 'night';
    return <String, Object?>{
      'version': 1,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
      'dark': dark,
      'location': settings.locationLabel,
      'hero': hero,
      'now': now.millisecondsSinceEpoch,
      'prayers': <String>[for (final p in obligatoryPrayers) p.name],
      'labels': <String, String>{
        for (final p in obligatoryPrayers) p.name: p.arabic,
      },
      'days': days,
      'config': config.toJson(),
    };
  }

  static String _formatTimeAr(DateTime t) {
    final h24 = t.hour;
    final suffix = h24 < 12 ? 'ص' : 'م';
    var h = h24 % 12;
    if (h == 0) h = 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} $suffix';
  }

  static int _epochMs(DateTime wall, double offsetHours) {
    final utc = DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
      wall.hour,
      wall.minute,
      wall.second,
    );
    return utc
        .subtract(Duration(minutes: (offsetHours * 60).round()))
        .millisecondsSinceEpoch;
  }
}
