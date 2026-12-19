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

/// The gallery's visual families, in gallery order. Native widget providers
/// use the same keys.
enum PrayerWidgetFamily {
  circular,
  glassBar,
  gridImage,
  grid,
  arc,
  list,
  minimal,
  date,
}

extension PrayerWidgetFamilyKey on PrayerWidgetFamily {
  String get key => switch (this) {
    PrayerWidgetFamily.circular => 'circular',
    PrayerWidgetFamily.glassBar => 'glassBar',
    PrayerWidgetFamily.gridImage => 'gridImage',
    PrayerWidgetFamily.grid => 'grid',
    PrayerWidgetFamily.arc => 'arc',
    PrayerWidgetFamily.list => 'list',
    PrayerWidgetFamily.minimal => 'minimal',
    PrayerWidgetFamily.date => 'date',
  };
  String get arabic => switch (this) {
    PrayerWidgetFamily.circular => 'الدائرة الشفافة',
    PrayerWidgetFamily.glassBar => 'الشريط الزجاجي',
    PrayerWidgetFamily.gridImage => 'بطاقة الصورة',
    PrayerWidgetFamily.grid => 'شبكة اليوم',
    PrayerWidgetFamily.arc => 'قوس النهار',
    PrayerWidgetFamily.list => 'قائمة اليوم',
    PrayerWidgetFamily.minimal => 'المصغّر الشفاف',
    PrayerWidgetFamily.date => 'التاريخ بخط عربي',
  };
  String get hint => switch (this) {
    PrayerWidgetFamily.circular =>
      'دائرة شفافة: العدّاد أعلى داخلها، واسم الصلاة '
          'في الوسط، ووقتها تحته.',
    PrayerWidgetFamily.glassBar =>
      'شريط زجاجي واحد: الصلاة القادمة ووقتها، '
          'والعدّاد داخل كبسولة بيضاء.',
    PrayerWidgetFamily.gridImage =>
      'صورة من اليوم خلف البطاقة مع أوقات '
          'الصلوات الخمس في صف واحد.',
    PrayerWidgetFamily.grid =>
      'بطاقة هادئة تعرض الصلوات الخمس في صف واحد '
          'مع إبراز الصلاة القادمة.',
    PrayerWidgetFamily.arc =>
      'النهار قوس واحد، وكل صلاة نقطة على مسار '
          'الشمس من الفجر إلى العشاء.',
    PrayerWidgetFamily.list =>
      'قائمة اليوم كاملة: كل صلاة في سطر، والماضية '
          'عليها علامة، والقادمة مميّزة.',
    PrayerWidgetFamily.minimal =>
      'بلا صندوق وبلا حلقة: اسم الصلاة بخط عربي '
          'كبير، والوقت والعدّاد تحته.',
    PrayerWidgetFamily.date =>
      'اليوم بخط عربي كبير، والتاريخان الميلادي '
          'والهجري تحته.',
  };

  /// Home-screen footprint label shown under the design in the gallery.
  String get sizeLabel => switch (this) {
    PrayerWidgetFamily.circular => '2×2 · 3×3',
    PrayerWidgetFamily.glassBar => '4×1',
    PrayerWidgetFamily.gridImage => '4×2 · 4×3',
    PrayerWidgetFamily.grid => '4×2',
    PrayerWidgetFamily.arc => '4×2 · 4×3',
    PrayerWidgetFamily.list => '2×3 · 4×3',
    PrayerWidgetFamily.minimal => '2×1 · 2×2',
    PrayerWidgetFamily.date => '4×2',
  };

  /// Sizes this design can be placed at; a single entry means the gallery
  /// shows no size choice for it.
  List<PrayerWidgetSize> get supportedSizes => switch (this) {
    PrayerWidgetFamily.circular => const [
      PrayerWidgetSize.small,
      PrayerWidgetSize.large,
    ],
    PrayerWidgetFamily.glassBar => const [PrayerWidgetSize.medium],
    PrayerWidgetFamily.gridImage => const [
      PrayerWidgetSize.medium,
      PrayerWidgetSize.large,
    ],
    PrayerWidgetFamily.grid => const [PrayerWidgetSize.medium],
    PrayerWidgetFamily.arc => const [
      PrayerWidgetSize.medium,
      PrayerWidgetSize.large,
    ],
    PrayerWidgetFamily.list => const [
      PrayerWidgetSize.small,
      PrayerWidgetSize.large,
    ],
    PrayerWidgetFamily.minimal => const [
      PrayerWidgetSize.small,
      PrayerWidgetSize.medium,
    ],
    PrayerWidgetFamily.date => const [PrayerWidgetSize.medium],
  };

  PrayerWidgetSize get defaultSize => switch (this) {
    PrayerWidgetFamily.circular => PrayerWidgetSize.large,
    PrayerWidgetFamily.list => PrayerWidgetSize.large,
    _ => PrayerWidgetSize.medium,
  };

  /// Background a fresh instance of this design starts with: the transparent
  /// designs stay transparent, the bar is glass, the cards are dark.
  PrayerWidgetBackgroundMode get defaultBackgroundMode => switch (this) {
    PrayerWidgetFamily.circular ||
    PrayerWidgetFamily.minimal => PrayerWidgetBackgroundMode.transparent,
    PrayerWidgetFamily.glassBar => PrayerWidgetBackgroundMode.glass,
    PrayerWidgetFamily.gridImage ||
    PrayerWidgetFamily.grid ||
    PrayerWidgetFamily.arc ||
    PrayerWidgetFamily.list ||
    PrayerWidgetFamily.date => PrayerWidgetBackgroundMode.dark,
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

/// How a widget paints behind its elements. Serialised by [key]; a config
/// saved before this existed has no key and falls back to the family's
/// default mode.
enum PrayerWidgetBackgroundMode { transparent, glass, dark, light }

extension PrayerWidgetBackgroundModeKey on PrayerWidgetBackgroundMode {
  String get key => name;
  String get arabic => switch (this) {
    PrayerWidgetBackgroundMode.transparent => 'شفافة',
    PrayerWidgetBackgroundMode.glass => 'زجاجية',
    PrayerWidgetBackgroundMode.dark => 'داكنة',
    PrayerWidgetBackgroundMode.light => 'فاتحة',
  };

  static PrayerWidgetBackgroundMode? fromKey(Object? key) {
    for (final mode in PrayerWidgetBackgroundMode.values) {
      if (mode.key == key) return mode;
    }
    return null;
  }
}

/// One curated colour in the gallery's palette. White and black are first so
/// the plain choices are always one tap away.
class PrayerWidgetSwatch {
  const PrayerWidgetSwatch(this.name, this.argb);
  final String name;
  final int argb;
}

/// The curated palette shared by every widget element. It deliberately starts
/// with plain white and plain black, then a restrained range of ink, jewel and
/// earth tones that stay readable on both light and dark wallpapers. The gold
/// and emerald are Khatwa's own tokens (`gold` / `pri` in the light theme).
const List<PrayerWidgetSwatch> kPrayerWidgetPalette = <PrayerWidgetSwatch>[
  PrayerWidgetSwatch('أبيض', 0xFFFFFFFF),
  PrayerWidgetSwatch('أسود', 0xFF000000),
  PrayerWidgetSwatch('عاجي', 0xFFF4EFE4),
  PrayerWidgetSwatch('رملي', 0xFFD8C3A5),
  PrayerWidgetSwatch('ذهبي', 0xFFC08A2E),
  PrayerWidgetSwatch('وردي', 0xFFD98C9B),
  PrayerWidgetSwatch('زيتوني', 0xFF9CB4A3),
  PrayerWidgetSwatch('زمردي', 0xFF0E5A4F),
  PrayerWidgetSwatch('أزرق مخضر', 0xFF2B7A78),
  PrayerWidgetSwatch('سماوي', 0xFF6BA3C9),
  PrayerWidgetSwatch('نيلي', 0xFF5B6BB5),
  PrayerWidgetSwatch('بنفسجي', 0xFF8E6C9E),
  PrayerWidgetSwatch('طيني', 0xFFC77B58),
  PrayerWidgetSwatch('فحمي', 0xFF3B4252),
];

String prayerWidgetSwatchName(int argb) {
  for (final swatch in kPrayerWidgetPalette) {
    if (swatch.argb == argb) return swatch.name;
  }
  return '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
}

/// Member-tunable appearance for the widgets. Every element has its own
/// colour — ring/highlight, countdown, prayer name, prayer time and title —
/// plus a background mode, and the config is saved per placed widget
/// instance. A fresh config is white on the family's default background.
class PrayerWidgetConfig {
  const PrayerWidgetConfig({
    this.family = PrayerWidgetFamily.circular,
    this.size = PrayerWidgetSize.medium,
    this.ringColor = 0xFFFFFFFF,
    this.countdownColor = 0xFFFFFFFF,
    this.nameColor = 0xFFFFFFFF,
    this.timeColor = 0xFFFFFFFF,
    this.titleColor = 0xFFFFFFFF,
    this.backgroundColor = 0xFF13211D,
    this.opacity = 0.9,
    this.backgroundMode,
    this.showIqama = true,
  });

  /// The harmonious starting point for a fresh instance of [family]: white
  /// elements, the family's default size and background mode.
  factory PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily family) =>
      PrayerWidgetConfig(
        family: family,
        size: family.defaultSize,
        // The image card is a photo first: its dark overlay starts light
        // enough that the time-of-day image stays visible.
        opacity: family == PrayerWidgetFamily.gridImage ? 0.35 : 0.9,
      );

  factory PrayerWidgetConfig.fromJson(Map<String, dynamic> map) {
    var family = PrayerWidgetFamily.circular;
    for (final f in PrayerWidgetFamily.values) {
      if (f.key == map['family']) family = f;
    }
    var size = PrayerWidgetSize.medium;
    for (final s in PrayerWidgetSize.values) {
      if (s.key == map['size']) size = s;
    }
    int read(String key, int fallback) =>
        (map[key] as num?)?.toInt() ?? fallback;
    final ring = read('ringColor', 0xFFFFFFFF);
    return PrayerWidgetConfig(
      family: family,
      size: size,
      ringColor: ring,
      // Older configs only carried ringColor; falling back to it keeps their
      // look intact while new configs always serialise every element.
      countdownColor: read('countdownColor', ring),
      nameColor: read('nameColor', ring),
      timeColor: read('timeColor', ring),
      titleColor: read('titleColor', 0xFFFFFFFF),
      backgroundColor: read('backgroundColor', 0xFF13211D),
      opacity: ((map['opacity'] as num?)?.toDouble() ?? 0.9).clamp(0.0, 1.0),
      // Absent in configs saved before background modes existed; null means
      // "the family's default", resolved by [effectiveBackgroundMode].
      backgroundMode: PrayerWidgetBackgroundModeKey.fromKey(
        map['backgroundMode'],
      ),
      showIqama: map['showIqama'] is! bool || map['showIqama'] as bool,
    );
  }

  final PrayerWidgetFamily family;
  final PrayerWidgetSize size;
  final int ringColor;
  final int countdownColor;
  final int nameColor;
  final int timeColor;
  final int titleColor;
  final int backgroundColor;
  final double opacity;

  /// Null until the member picks a background; see [effectiveBackgroundMode].
  final PrayerWidgetBackgroundMode? backgroundMode;

  /// Whether the widget switches to the iqama countdown after the adhan.
  /// The iqama duration itself is app-determined (prayer settings), never
  /// chosen per widget.
  final bool showIqama;

  PrayerWidgetBackgroundMode get effectiveBackgroundMode =>
      backgroundMode ?? family.defaultBackgroundMode;

  /// Every element colour, for checks like "are they all still white?".
  List<int> get elementColors => [
    ringColor,
    countdownColor,
    nameColor,
    timeColor,
    titleColor,
  ];

  /// The base-colour choice: one colour for every element at once.
  PrayerWidgetConfig withBaseColor(int argb) => copyWith(
    ringColor: argb,
    countdownColor: argb,
    nameColor: argb,
    timeColor: argb,
    titleColor: argb,
  );

  /// Switches the background, keeping the elements readable: choosing the
  /// light background turns white elements black, and leaving it turns black
  /// elements back to white. Colours the member chose deliberately (anything
  /// but plain white/black) are never touched.
  PrayerWidgetConfig applyingBackgroundMode(PrayerWidgetBackgroundMode mode) {
    const white = 0xFFFFFFFF;
    const black = 0xFF000000;
    int flip(int color) {
      if (mode == PrayerWidgetBackgroundMode.light && color == white) {
        return black;
      }
      if (mode != PrayerWidgetBackgroundMode.light &&
          effectiveBackgroundMode == PrayerWidgetBackgroundMode.light &&
          color == black) {
        return white;
      }
      return color;
    }

    return copyWith(
      backgroundMode: mode,
      ringColor: flip(ringColor),
      countdownColor: flip(countdownColor),
      nameColor: flip(nameColor),
      timeColor: flip(timeColor),
      titleColor: flip(titleColor),
    );
  }

  PrayerWidgetConfig copyWith({
    PrayerWidgetFamily? family,
    PrayerWidgetSize? size,
    int? ringColor,
    int? countdownColor,
    int? nameColor,
    int? timeColor,
    int? titleColor,
    int? backgroundColor,
    double? opacity,
    PrayerWidgetBackgroundMode? backgroundMode,
    bool? showIqama,
  }) => PrayerWidgetConfig(
    family: family ?? this.family,
    size: size ?? this.size,
    ringColor: ringColor ?? this.ringColor,
    countdownColor: countdownColor ?? this.countdownColor,
    nameColor: nameColor ?? this.nameColor,
    timeColor: timeColor ?? this.timeColor,
    titleColor: titleColor ?? this.titleColor,
    backgroundColor: backgroundColor ?? this.backgroundColor,
    opacity: opacity ?? this.opacity,
    backgroundMode: backgroundMode ?? this.backgroundMode,
    showIqama: showIqama ?? this.showIqama,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'family': family.key,
    'size': size.key,
    'ringColor': ringColor,
    'countdownColor': countdownColor,
    'nameColor': nameColor,
    'timeColor': timeColor,
    'titleColor': titleColor,
    'backgroundColor': backgroundColor,
    'opacity': opacity,
    'backgroundMode': effectiveBackgroundMode.key,
    'showIqama': showIqama,
  };
}

/// Writes a compact, self-contained 32-day prayer schedule to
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

  /// The widget's compact 12-hour clock: zero-padded, no suffix, e.g. 03:04.
  /// The value is the same prayer time the app shows, only formatted for the
  /// compact widget canvas.
  static String formatTimeShort(DateTime t) {
    var h = t.hour % 12;
    if (h == 0) h = 12;
    return '${h.toString().padLeft(2, '0')}:'
        '${t.minute.toString().padLeft(2, '0')}';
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
        // Sunrise rides along for the day-arc widget's sixth dot; it is
        // not a prayer and never drives the countdown state machine.
        'sunriseMs': _epochMs(times[Prayer.sunrise], offsetHours),
        'times': <String, Map<String, Object?>>{
          for (final p in obligatoryPrayers)
            p.name: <String, Object?>{
              'ms': _epochMs(times[p], offsetHours),
              'iqamaMinutes': settings.iqamaMinutesFor(p),
              'time': _formatTimeAr(times[p]),
              'timeShort': formatTimeShort(times[p]),
            },
        },
      });
    }
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    final yesterdayOffset = utcOffsetHoursForSettings(settings, yesterday);
    final yesterdayTimes = calculatePrayerTimes(
      date: yesterday,
      latitude: settings.latitude,
      longitude: settings.longitude,
      utcOffsetHours: yesterdayOffset,
      method: settings.method,
      madhab: settings.madhab,
      adjustments: settings.adjustments,
      highLatitudeRule: settings.highLatitudeRule,
      isRamadan: isRamadanDate(yesterday),
    );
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
      'previousIshaMs': _epochMs(yesterdayTimes[Prayer.isha], yesterdayOffset),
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
