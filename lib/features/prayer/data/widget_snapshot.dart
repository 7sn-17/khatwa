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
  timeDate,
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
    PrayerWidgetFamily.timeDate => 'timeDate',
  };
  String get arabic => switch (this) {
    PrayerWidgetFamily.circular => 'الدائرة الشفافة',
    PrayerWidgetFamily.glassBar => 'الشريط الزجاجي',
    PrayerWidgetFamily.gridImage => 'بطاقة الصورة',
    PrayerWidgetFamily.grid => 'شبكة اليوم',
    PrayerWidgetFamily.arc => 'قوس النهار',
    PrayerWidgetFamily.list => 'قائمة اليوم',
    PrayerWidgetFamily.minimal => 'المصغّر الشفاف',
    PrayerWidgetFamily.timeDate => 'الوقت والتاريخ',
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
    PrayerWidgetFamily.timeDate =>
      'دائرة كبيرة: التاريخ الهجري، والساعة، والصلاة '
          'القادمة، والوقت المتبقي حتى الأذان.',
  };

  /// Home-screen hint shown under the design in the gallery. The member
  /// resizes a placed widget directly on the home screen.
  String get sizeLabel => 'قابلة للتحجيم على الشاشة';
}

/// The surface a placed widget draws behind its content. The image card is the
/// one family whose background is the photo and never offers this choice.
enum PrayerWidgetBackground {
  transparent('transparent', 'شفافة'),
  glass('glass', 'زجاجية'),
  dark('dark', 'صلبة داكنة'),
  light('light', 'صلبة فاتحة'),
  liquid('liquid', 'سائلة'),
  night('night', 'ليلية متدرجة'),
  golden('golden', 'ذهبية'),
  mist('mist', 'ضبابية'),
  waves('waves', 'مموّجة');

  PrayerWidgetBackground(this.key, this.arabic);
  final String key;
  final String arabic;
}

const List<PrayerWidgetBackground> kPrayerWidgetBackgrounds =
    PrayerWidgetBackground.values;

/// The circular widget's countdown: hours and minutes only once an hour or
/// more remains (`5:29`), and minutes with seconds under an hour (`12:34`).
/// Negative durations clamp at zero.
String formatCircleCountdown(Duration remaining) {
  final safe = remaining.isNegative ? Duration.zero : remaining;
  String two(int v) => v.toString().padLeft(2, '0');
  if (safe.inHours >= 1) {
    final h = safe.inHours;
    final m = safe.inMinutes % 60;
    return '$h:${two(m)}';
  }
  final m = safe.inMinutes % 60;
  final s = safe.inSeconds % 60;
  return '${two(m)}:${two(s)}';
}

/// The compact remaining-time wording for the time/date circle, e.g. «5س 29د».
/// Negative durations are clamped at zero, so the widget can never show a
/// value below zero.
String formatCompactRemaining(Duration remaining) {
  final safe = remaining.isNegative ? Duration.zero : remaining;
  final totalMinutes = safe.inMinutes;
  if (totalMinutes <= 0) return '0د';
  final h = totalMinutes ~/ 60;
  final m = totalMinutes % 60;
  if (h > 0) return m > 0 ? '$hس $mد' : '$hس';
  return '$mد';
}

/// The remaining line for the time/date circle: «الإقامة 12د» during iqama.
String formatWidgetRemaining(Duration remaining, {bool iqama = false}) {
  final compact = formatCompactRemaining(remaining);
  return iqama ? 'الإقامة $compact' : compact;
}

const List<String> _arabicIndicDigits = <String>[
  '٠',
  '١',
  '٢',
  '٣',
  '٤',
  '٥',
  '٦',
  '٧',
  '٨',
  '٩',
];

String arabicIndicNumber(int value) => value
    .toString()
    .split('')
    .map((ch) => _arabicIndicDigits[int.parse(ch)])
    .join();

int? _parseDayNumber(String raw) {
  final normalized = raw.replaceAllMapped(RegExp('[٠-٩]'), (m) {
    return '${m.group(0)!.codeUnitAt(0) - 0x0660}';
  });
  return int.tryParse(normalized);
}

/// The Hijri day number (Arabic-Indic) and Arabic month name for the
/// time/date circle. [ummAlQuraLabel] is the native Umm al-Qura label already
/// used everywhere else; when it is absent (or unreadable) the app's tabular
/// fallback is the only other source. Never a second native calculation.
({String day, String month}) hijriDayMonth(
  DateTime date, {
  String? ummAlQuraLabel,
}) {
  int? day;
  var month = '';
  final label = ummAlQuraLabel?.trim();
  if (label != null && label.isNotEmpty) {
    final monthIndex = hijriMonthNames.indexWhere(label.contains);
    if (monthIndex >= 0) month = hijriMonthNames[monthIndex];
    final match = RegExp('[0-9٠-٩]+').firstMatch(label);
    if (match != null) day = _parseDayNumber(match.group(0)!);
  }
  if (day == null || month.isEmpty) {
    final fallback = hijriFromGregorian(date);
    day ??= fallback.day;
    if (month.isEmpty) month = hijriMonthNames[fallback.month - 1];
  }
  return (day: arabicIndicNumber(day), month: month);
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

/// The range of the per-instance inner-content size control. It scales the
/// widget's own text, ring, icons and spacing inside its placed bounds; it
/// never changes the widget's footprint or follows the phone's font size.
const double kPrayerWidgetContentScaleMin = 0.7;
const double kPrayerWidgetContentScaleMax = 1.6;
const double kPrayerWidgetContentScaleDefault = 1;

double normalizePrayerWidgetContentScale(Object? raw) {
  if (raw is num && raw.isFinite) {
    return raw.toDouble().clamp(
      kPrayerWidgetContentScaleMin,
      kPrayerWidgetContentScaleMax,
    );
  }
  return kPrayerWidgetContentScaleDefault;
}

/// Member-tunable appearance for the widgets. Every element has its own
/// colour — ring/highlight, countdown, prayer name, prayer time, title, plus
/// the time/date circle's date, clock, prayer line and remaining line — and
/// the background type, colours and [contentScale] are saved per placed
/// widget instance. The surface is one of the nine materials; the image card
/// keeps its photo.
class PrayerWidgetConfig {
  const PrayerWidgetConfig({
    this.family = PrayerWidgetFamily.circular,
    this.background = PrayerWidgetBackground.transparent,
    this.ringColor = 0xFFFFFFFF,
    this.countdownColor = 0xFFFFFFFF,
    this.nameColor = 0xFFFFFFFF,
    this.timeColor = 0xFFFFFFFF,
    this.titleColor = 0xFFFFFFFF,
    this.dateColor = 0xFFFFFFFF,
    this.clockColor = 0xFFFFFFFF,
    this.prayerLineColor = 0xFFFFFFFF,
    this.remainingColor = 0xFFFFFFFF,
    this.showIqama = true,
    this.contentScale = kPrayerWidgetContentScaleDefault,
  });

  /// The harmonious starting point for a fresh instance of [family].
  factory PrayerWidgetConfig.defaultsFor(PrayerWidgetFamily family) {
    final background = defaultBackgroundFor(family);
    final color = defaultColorFor(background);
    return PrayerWidgetConfig(
      family: family,
      background: background,
      ringColor: color,
      countdownColor: color,
      nameColor: color,
      timeColor: color,
      titleColor: color,
      dateColor: color,
      clockColor: color,
      prayerLineColor: color,
      remainingColor: color,
    );
  }

  factory PrayerWidgetConfig.fromJson(Map<String, dynamic> map) {
    var family = PrayerWidgetFamily.circular;
    for (final f in PrayerWidgetFamily.values) {
      if (f.key == map['family']) family = f;
    }
    var background = defaultBackgroundFor(family);
    final rawBackground = map['background'];
    if (rawBackground is String) {
      for (final b in PrayerWidgetBackground.values) {
        if (b.key == rawBackground) background = b;
      }
    }
    int read(String key, int fallback) =>
        (map[key] as num?)?.toInt() ?? fallback;
    final defaultColor = defaultColorFor(background);
    final ring = read('ringColor', defaultColor);
    return PrayerWidgetConfig(
      family: family,
      background: background,
      ringColor: ring,
      // Older configs only carried ringColor; falling back to it keeps their
      // look intact while new configs always serialise every element.
      countdownColor: read('countdownColor', ring),
      nameColor: read('nameColor', ring),
      timeColor: read('timeColor', ring),
      titleColor: read('titleColor', defaultColor),
      dateColor: read('dateColor', ring),
      clockColor: read('clockColor', ring),
      prayerLineColor: read('prayerLineColor', ring),
      remainingColor: read('remainingColor', ring),
      showIqama: map['showIqama'] is! bool || map['showIqama'] as bool,
      // Old configs carry no value; they keep the familiar 100% look.
      contentScale: normalizePrayerWidgetContentScale(map['contentScale']),
    );
  }

  /// The background a family keeps when the member has not chosen one: the
  /// existing look of every design (transparent circles/minimal, glass bar,
  /// dark cards) is preserved.
  static PrayerWidgetBackground defaultBackgroundFor(
    PrayerWidgetFamily family,
  ) => switch (family) {
    PrayerWidgetFamily.circular ||
    PrayerWidgetFamily.minimal ||
    PrayerWidgetFamily.gridImage ||
    PrayerWidgetFamily.timeDate => PrayerWidgetBackground.transparent,
    PrayerWidgetFamily.glassBar => PrayerWidgetBackground.glass,
    PrayerWidgetFamily.grid ||
    PrayerWidgetFamily.arc ||
    PrayerWidgetFamily.list => PrayerWidgetBackground.dark,
  };

  /// The harmonious default text family for a background: white on
  /// transparent/dark/glass/liquid/night/waves, black on the light-family
  /// surfaces (light, mist, golden).
  static int defaultColorFor(PrayerWidgetBackground background) =>
      switch (background) {
        PrayerWidgetBackground.light ||
        PrayerWidgetBackground.mist ||
        PrayerWidgetBackground.golden => 0xFF000000,
        PrayerWidgetBackground.transparent ||
        PrayerWidgetBackground.glass ||
        PrayerWidgetBackground.dark ||
        PrayerWidgetBackground.liquid ||
        PrayerWidgetBackground.night ||
        PrayerWidgetBackground.waves => 0xFFFFFFFF,
      };

  final PrayerWidgetFamily family;
  final PrayerWidgetBackground background;
  final int ringColor;
  final int countdownColor;
  final int nameColor;
  final int timeColor;
  final int titleColor;
  final int dateColor;
  final int clockColor;
  final int prayerLineColor;
  final int remainingColor;

  /// Whether the widget switches to the iqama countdown after the adhan.
  /// The iqama duration itself is app-determined (prayer settings), never
  /// chosen per widget.
  final bool showIqama;

  /// Inner-content multiplier, 0.70–1.60, default 1.00. Scales the text,
  /// countdown and spacing inside the placed widget bounds. The rings of the
  /// two circular designs stay fixed as part of their frame.
  final double contentScale;

  /// The percentage shown beside the slider (e.g. 100).
  int get contentScalePercent => (contentScale * 100).round();

  /// Every element colour, for checks like "are they all still white?".
  List<int> get elementColors => [
    ringColor,
    countdownColor,
    nameColor,
    timeColor,
    titleColor,
    dateColor,
    clockColor,
    prayerLineColor,
    remainingColor,
  ];

  /// The base-colour choice: one colour for every element at once.
  PrayerWidgetConfig withBaseColor(int argb) => copyWith(
    ringColor: argb,
    countdownColor: argb,
    nameColor: argb,
    timeColor: argb,
    titleColor: argb,
    dateColor: argb,
    clockColor: argb,
    prayerLineColor: argb,
    remainingColor: argb,
  );

  /// Changes the surface without silently overriding the member's own
  /// colours: only a still-default palette follows the new background's
  /// harmonious default (white on dark/glass/liquid, black on light).
  PrayerWidgetConfig withBackground(PrayerWidgetBackground next) {
    final previousDefault = defaultColorFor(background);
    final stillDefault = elementColors.every((c) => c == previousDefault);
    final changed = copyWith(background: next);
    return stillDefault
        ? changed.withBaseColor(defaultColorFor(next))
        : changed;
  }

  PrayerWidgetConfig copyWith({
    PrayerWidgetFamily? family,
    PrayerWidgetBackground? background,
    int? ringColor,
    int? countdownColor,
    int? nameColor,
    int? timeColor,
    int? titleColor,
    int? dateColor,
    int? clockColor,
    int? prayerLineColor,
    int? remainingColor,
    bool? showIqama,
    double? contentScale,
  }) => PrayerWidgetConfig(
    family: family ?? this.family,
    background: background ?? this.background,
    ringColor: ringColor ?? this.ringColor,
    countdownColor: countdownColor ?? this.countdownColor,
    nameColor: nameColor ?? this.nameColor,
    timeColor: timeColor ?? this.timeColor,
    titleColor: titleColor ?? this.titleColor,
    dateColor: dateColor ?? this.dateColor,
    clockColor: clockColor ?? this.clockColor,
    prayerLineColor: prayerLineColor ?? this.prayerLineColor,
    remainingColor: remainingColor ?? this.remainingColor,
    showIqama: showIqama ?? this.showIqama,
    contentScale: normalizePrayerWidgetContentScale(
      contentScale ?? this.contentScale,
    ),
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'family': family.key,
    'background': background.key,
    'ringColor': ringColor,
    'countdownColor': countdownColor,
    'nameColor': nameColor,
    'timeColor': timeColor,
    'titleColor': titleColor,
    'dateColor': dateColor,
    'clockColor': clockColor,
    'prayerLineColor': prayerLineColor,
    'remainingColor': remainingColor,
    'showIqama': showIqama,
    'contentScale': contentScale,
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
