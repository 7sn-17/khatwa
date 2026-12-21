import 'dart:math' as math;

import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:khatwa/features/prayer/presentation/widget_surface.dart';
import 'package:material_ui/material_ui.dart';

const String _sans = 'IBM Plex Sans Arabic';
const String _amiri = 'Amiri';
const List<Shadow> _widgetShadows = [
  Shadow(color: Color(0x99000000), offset: Offset(0, 1), blurRadius: 2),
];

/// Everything a widget design needs to draw itself, detached from the
/// controller so the gallery (and tests) can feed live or fixed data.
///
/// [prayer]/[time] are what the design names: normally the next prayer and
/// its adhan time; during the iqama phase they are the prayer whose adhan
/// just passed and its iqama time, with [iqamaPhase] set and the countdown
/// running to the iqama instead.
class PrayerWidgetPreviewData {
  const PrayerWidgetPreviewData({
    required this.now,
    required this.prayer,
    required this.time,
    required this.countdown,
    required this.times,
    this.location = '',
    this.heroAsset = 'assets/prayer/hero_day.jpg',
    this.iqamaPhase = false,
    this.iqamaTime,
    this.progress = 0,
    this.hijriOverride,
  });

  /// Live data from the app's own engine. When [showIqama] is false the
  /// iqama phase is skipped entirely and the next prayer is shown, exactly
  /// as the placed widget behaves.
  factory PrayerWidgetPreviewData.fromController(
    PrayerController controller, {
    bool showIqama = true,
  }) {
    final now = controller.now;
    final today = controller.today;
    final times = <Prayer, DateTime>{
      for (final p in Prayer.values) p: today[p],
    };
    Prayer? active;
    for (final p in obligatoryPrayers) {
      if (!today[p].isAfter(now)) active = p;
    }
    final iqamaMinutes = active == null
        ? 0
        : controller.iqamaMinutesFor(active);
    final iqamaAt = active == null || iqamaMinutes <= 0
        ? null
        : today[active].add(Duration(minutes: iqamaMinutes));
    final iqamaPhase =
        showIqama &&
        active != null &&
        iqamaAt != null &&
        now.isBefore(iqamaAt) &&
        !now.isBefore(today[active]);
    final next = controller.next;
    if (iqamaPhase) {
      return PrayerWidgetPreviewData(
        now: now,
        prayer: active,
        time: iqamaAt,
        countdown: iqamaAt.difference(now),
        times: times,
        location: controller.settings.locationLabel,
        heroAsset: controller.heroAsset,
        iqamaPhase: true,
        iqamaTime: iqamaAt,
        progress:
            (now.difference(today[active]).inMilliseconds /
                    Duration(minutes: iqamaMinutes).inMilliseconds)
                .clamp(0.0, 1.0),
      );
    }
    final total = next.time.difference(next.periodStart).inSeconds;
    return PrayerWidgetPreviewData(
      now: now,
      prayer: next.prayer,
      time: next.time,
      countdown: next.time.difference(now),
      times: times,
      location: controller.settings.locationLabel,
      heroAsset: controller.heroAsset,
      progress: total <= 0
          ? 0
          : ((now.difference(next.periodStart).inSeconds / total).clamp(
              0.0,
              1.0,
            )),
    );
  }

  final DateTime now;
  final Prayer prayer;

  /// Adhan time, or the iqama time while [iqamaPhase].
  final DateTime time;
  final Duration countdown;

  /// Today's six times (including sunrise, for the day arc).
  final Map<Prayer, DateTime> times;
  final String location;
  final String heroAsset;
  final bool iqamaPhase;
  final DateTime? iqamaTime;

  /// Elapsed share of the current window (previous prayer → target, or
  /// adhan → iqama), for the ring and the arc.
  final double progress;

  /// Umm al-Qura Hijri label from the native calendar (the single source
  /// the placed widgets use); null falls back to the tabular estimate.
  final String? hijriOverride;

  String get countdownText => formatCountdown(countdown);
  String get countdownLabel =>
      iqamaPhase ? 'متبقٍّ على الإقامة' : 'متبقٍّ على الأذان';
  String get chipLabel => iqamaPhase ? 'الإقامة بعد' : 'بعد';

  /// The prayer to highlight in the day designs: today's next prayer, or the
  /// one in its iqama phase. Null when the next prayer is tomorrow's Fajr.
  Prayer? get highlighted {
    if (iqamaPhase) return prayer;
    final t = times[prayer];
    if (t == null || t.isBefore(now)) return null;
    return prayer;
  }

  bool isDone(Prayer p) {
    final t = times[p];
    return t != null && t.isBefore(now) && p != highlighted;
  }

  static const List<String> _weekdays = [
    'الاثنين',
    'الثُّلَاثَاء',
    'الأَرْبِعَاء',
    'الخَمِيس',
    'الجُمُعَة',
    'السَّبْت',
    'الأَحَد',
  ];
  static const List<String> _gregorianMonths = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  String get weekdayLabel => _weekdays[now.weekday - 1];
  String get gregorianLabel =>
      '${now.day} ${_gregorianMonths[now.month - 1]} ${now.year}';
  String get hijriLabel {
    final override = hijriOverride;
    if (override != null && override.isNotEmpty) return override;
    final h = hijriFromGregorian(now);
    return '${h.day} ${hijriMonthNames[h.month - 1]} ${h.year} هـ';
  }

  PrayerWidgetPreviewData withHijri(String? label) =>
      label == null || label.isEmpty
      ? this
      : PrayerWidgetPreviewData(
          now: now,
          prayer: prayer,
          time: time,
          countdown: countdown,
          times: times,
          location: location,
          heroAsset: heroAsset,
          iqamaPhase: iqamaPhase,
          iqamaTime: iqamaTime,
          progress: progress,
          hijriOverride: label,
        );

  String get dateLine => '$gregorianLabel · $hijriLabel';

  /// The two-line Hijri date of the time/date circle: Arabic-Indic day number
  /// and the Arabic month name, from the same Umm al-Qura source as
  /// [hijriLabel].
  ({String day, String month}) get hijriDayMonthParts =>
      hijriDayMonth(now, ummAlQuraLabel: hijriOverride);

  /// Compact remaining time for the time/date circle, clamped at zero and
  /// labelled «الإقامة» during the iqama phase.
  String get compactRemaining =>
      formatWidgetRemaining(countdown, iqama: iqamaPhase);
}

/// Renders the true visual design of a home-screen widget inside the app so
/// the gallery preview and the widgets themselves cannot drift apart.
///
/// Every size inside is a fraction of the box the preview is given (the
/// simulation's container-relative rule), so resizing never pushes a number
/// out of its ring, bar or card. With no bounded box it falls back to
/// [sizeFor]. Feed it either the live [controller] or fixed [data].
class PrayerWidgetPreview extends StatelessWidget {
  const PrayerWidgetPreview({
    required this.config,
    this.controller,
    this.data,
    this.hijriLabel,
    super.key,
  }) : assert(
         controller != null || data != null,
         'PrayerWidgetPreview needs a controller or data',
       );

  final PrayerWidgetConfig config;
  final PrayerController? controller;
  final PrayerWidgetPreviewData? data;

  /// Native Umm al-Qura Hijri label, when the gallery has fetched it.
  final String? hijriLabel;

  /// The design's natural footprint (aspect first) at each gallery size.
  /// The design's natural footprint. It is resizable on the home screen, so
  /// there is one canonical preview shape per family.
  static Size sizeFor(PrayerWidgetFamily family) {
    return switch (family) {
      PrayerWidgetFamily.circular => const Size(140, 140),
      PrayerWidgetFamily.glassBar => const Size(340, 76),
      PrayerWidgetFamily.gridImage => const Size(340, 170),
      PrayerWidgetFamily.grid => const Size(340, 170),
      PrayerWidgetFamily.arc => const Size(340, 185),
      PrayerWidgetFamily.list => const Size(340, 255),
      PrayerWidgetFamily.minimal => const Size(190, 175),
      PrayerWidgetFamily.timeDate => const Size(160, 160),
    };
  }

  @override
  Widget build(BuildContext context) {
    final d =
        (data ??
                PrayerWidgetPreviewData.fromController(
                  controller!,
                  showIqama: config.showIqama,
                ))
            .withHijri(hijriLabel);
    final shape = sizeFor(config.family);
    return Directionality(
      textDirection: TextDirection.rtl,
      // A home-screen widget canvas: the replica keeps its own proportions
      // instead of inheriting the app's font scaling, and every line also
      // scales down to fit, so nothing can overflow its bounds.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1,
        child: DefaultTextStyle(
          style: const TextStyle(decoration: TextDecoration.none),
          child: LayoutBuilder(
            builder: (context, constraints) {
              var w = shape.width;
              var h = shape.height;
              if (constraints.hasBoundedWidth && constraints.hasBoundedHeight) {
                w = constraints.maxWidth;
                h = constraints.maxHeight;
              } else if (constraints.hasBoundedWidth) {
                w = constraints.maxWidth;
                h = w * shape.height / shape.width;
              } else if (constraints.hasBoundedHeight) {
                h = constraints.maxHeight;
                w = h * shape.width / shape.height;
              }
              return SizedBox(
                width: w,
                height: h,
                child: _Design(config: config, data: d, width: w, height: h),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Design extends StatelessWidget {
  const _Design({
    required this.config,
    required this.data,
    required this.width,
    required this.height,
  });

  final PrayerWidgetConfig config;
  final PrayerWidgetPreviewData data;
  final double width;
  final double height;

  Color get ring => Color(config.ringColor);
  Color get count => Color(config.countdownColor);
  Color get name => Color(config.nameColor);
  Color get time => Color(config.timeColor);
  Color get title => Color(config.titleColor);
  Color get date => Color(config.dateColor);
  Color get clock => Color(config.clockColor);
  Color get prayerLine => Color(config.prayerLineColor);
  Color get remaining => Color(config.remainingColor);

  /// Inner-content multiplier (0.70–1.60). Every size below is written at
  /// 100% and multiplied by this once; the frame/background never scales.
  double get _scale => config.contentScale;

  double _s(double base) => base * _scale;

  static Color dim(Color c) => c.withValues(alpha: 0.68);
  static Color on(Color c) =>
      c.computeLuminance() > 0.55 ? const Color(0xFF14181A) : Colors.white;

  /// Only a transparent surface defaults to a shadow on every text line, so
  /// white text remains legible on a bright wallpaper without any panel.
  static const List<Shadow> _transparentShadows = [
    Shadow(color: Color(0x80000000), offset: Offset(0, 1), blurRadius: 3),
  ];

  /// On light-family surfaces (light, mist, golden) dark ink gets at most a
  /// faint hint of shadow, never a heavy dark halo.
  static const List<Shadow> _lightInkShadows = [
    Shadow(color: Color(0x24000000), offset: Offset(0, 1), blurRadius: 1.5),
  ];

  List<Shadow>? get _autoShadows =>
      config.background == PrayerWidgetBackground.transparent
      ? _transparentShadows
      : null;

  List<Shadow> get _shadows => switch (config.background) {
    PrayerWidgetBackground.transparent => _transparentShadows,
    PrayerWidgetBackground.light ||
    PrayerWidgetBackground.mist ||
    PrayerWidgetBackground.golden => _lightInkShadows,
    _ => _widgetShadows,
  };

  /// Simulation clock: 3:04, no zero-padded hour.
  static String _short(DateTime t) {
    var h = t.hour % 12;
    if (h == 0) h = 12;
    return '$h:${t.minute.toString().padLeft(2, '0')}';
  }

  String get _timeShort => _short(data.time);
  String get _ampm => data.time.hour < 12 ? 'ص' : 'م';

  Widget _text(
    String value,
    double size,
    Color color, {
    FontWeight weight = FontWeight.w700,
    String family = _sans,
    TextAlign align = TextAlign.center,
    List<Shadow>? shadows,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        value,
        maxLines: 1,
        textAlign: align,
        style: TextStyle(
          fontFamily: family,
          fontSize: size,
          height: 1.15,
          fontWeight: weight,
          color: color,
          shadows: shadows ?? _autoShadows,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// A time with its small ص/م suffix, as one fitted line.
  Widget _timeText(
    DateTime t,
    double size,
    Color color, {
    List<Shadow>? shadows,
    FontWeight weight = FontWeight.w800,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text.rich(
        TextSpan(
          text: _short(t),
          children: [
            TextSpan(
              text: ' ${t.hour < 12 ? 'ص' : 'م'}',
              style: TextStyle(fontSize: size * 0.55, color: dim(color)),
            ),
          ],
        ),
        maxLines: 1,
        style: TextStyle(
          fontFamily: _sans,
          fontSize: size,
          height: 1.15,
          fontWeight: weight,
          color: color,
          shadows: shadows ?? _autoShadows,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// The chosen material behind a design, painted by the same renderer the
  /// native widget mirrors (`widget_surface.dart`). Transparent leaves the
  /// content on the wallpaper with only a subtle text shadow for legibility.
  Widget _shell(Widget child, {double? radius}) {
    final background = config.background;
    if (background == PrayerWidgetBackground.transparent) return child;
    final r = (radius ?? math.min(width, height) * 0.16).clamp(
      0.0,
      math.min(width, height) / 2,
    );
    final border = BorderRadius.circular(r);
    return ClipRRect(
      borderRadius: border,
      child: CustomPaint(
        painter: PrayerWidgetSurfacePainter(background: background, radius: r),
        child: child,
      ),
    );
  }

  EdgeInsets get _pad => EdgeInsets.symmetric(
    horizontal: width * 0.055 * _scale,
    vertical: height * 0.09 * _scale,
  );

  Widget _chip(double fontSize) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: fontSize * 0.9,
        vertical: fontSize * 0.38,
      ),
      decoration: BoxDecoration(
        color: title.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(fontSize * 2),
      ),
      child: _text(
        '${data.chipLabel} ${data.countdownText}',
        fontSize,
        count,
        weight: FontWeight.w800,
      ),
    );
  }

  Widget _header({
    required String heading,
    required String sub,
    required double fontSize,
  }) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _text(
                  heading,
                  fontSize,
                  title,
                  weight: FontWeight.w800,
                  align: TextAlign.start,
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _text(
                  sub,
                  fontSize * 0.72,
                  dim(title),
                  weight: FontWeight.w600,
                  align: TextAlign.start,
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: width * 0.03 * _scale),
        Flexible(
          child: Align(
            alignment: AlignmentDirectional.centerEnd,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: _chip(fontSize * 0.82),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return switch (config.family) {
      PrayerWidgetFamily.circular => _circular(),
      PrayerWidgetFamily.glassBar => _glassBar(),
      PrayerWidgetFamily.gridImage => _imageCard(),
      PrayerWidgetFamily.grid => _gridCard(),
      PrayerWidgetFamily.arc => _arcCard(),
      PrayerWidgetFamily.list => _listCard(),
      PrayerWidgetFamily.minimal => _minimal(),
      PrayerWidgetFamily.timeDate => _timeDate(),
    };
  }

  Widget _circular() {
    final side = math.min(width, height);
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _text(
          data.countdownText,
          _s(side * 0.105),
          count,
          weight: FontWeight.w800,
          shadows: _shadows,
        ),
        _text(
          data.countdownLabel,
          _s(side * 0.052),
          dim(count),
          shadows: _shadows,
        ),
        _text(
          data.prayer.arabic,
          _s(side * 0.185),
          name,
          family: _amiri,
          shadows: _shadows,
        ),
        _timeText(data.time, _s(side * 0.115), time, shadows: _shadows),
      ],
    );
    return Center(
      child: SizedBox(
        width: side,
        height: side,
        child: _shell(
          Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CircleProgressPainter(
                    color: ring,
                    progress: data.progress,
                    strokeScale: _scale,
                  ),
                ),
              ),
              // Central safe area: horizontal protection for the ring sides,
              // more vertical room so raising the content size can grow the
              // column before FittedBox scales it down as a last resort.
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: side * 0.21,
                  vertical: side * 0.09,
                ),
                child: Center(
                  child: FittedBox(fit: BoxFit.scaleDown, child: inner),
                ),
              ),
            ],
          ),
          radius: side / 2,
        ),
      ),
    );
  }

  Widget _glassBar() {
    final h = height;
    final label = data.iqamaPhase
        ? 'إقامة ${data.prayer.arabic}'
        : 'الصلاة القادمة';
    return _shell(
      Padding(
        padding: EdgeInsetsDirectional.only(
          start: width * 0.053 * _scale,
          end: width * 0.035 * _scale,
        ),
        child: Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: _text(label, _s(h * 0.2), dim(title)),
                    ),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _text(
                          data.prayer.arabic,
                          _s(h * 0.4),
                          name,
                          weight: FontWeight.w900,
                        ),
                        SizedBox(width: width * 0.03 * _scale),
                        _timeText(data.time, _s(h * 0.36), time),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(width: width * 0.055 * _scale),
            Flexible(
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: h * 0.22 * _scale,
                      vertical: h * 0.12 * _scale,
                    ),
                    decoration: BoxDecoration(
                      color: count,
                      borderRadius: BorderRadius.circular(h * _scale),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _text(
                          data.chipLabel,
                          _s(h * 0.18),
                          on(count).withValues(alpha: 0.75),
                        ),
                        _text(
                          data.countdownText,
                          _s(h * 0.34),
                          on(count),
                          weight: FontWeight.w900,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      radius: height / 2,
    );
  }

  Widget _columns() {
    final nameSize = _s(width * 0.039);
    final timeSize = _s(width * 0.047);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in obligatoryPrayers)
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: width * 0.006 * _scale),
              child: Opacity(
                opacity: data.isDone(p) ? 0.45 : 1,
                child: Container(
                  decoration: p == data.highlighted
                      ? BoxDecoration(
                          color: ring,
                          borderRadius: BorderRadius.circular(
                            width * 0.04 * _scale,
                          ),
                        )
                      : null,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _text(
                            p.arabic,
                            nameSize,
                            p == data.highlighted ? dim(on(ring)) : dim(name),
                          ),
                          _timeText(
                            data.times[p] ?? data.time,
                            timeSize,
                            p == data.highlighted ? on(ring) : time,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _gridCard() {
    return _shell(
      Padding(
        padding: _pad,
        child: Column(
          children: [
            _header(
              heading: 'مواقيت اليوم',
              sub: '${data.weekdayLabel} ${data.dateLine}',
              fontSize: _s(width * 0.046),
            ),
            SizedBox(height: height * 0.06 * _scale),
            Expanded(child: _columns()),
          ],
        ),
      ),
    );
  }

  Widget _imageCard() {
    final radius = BorderRadius.circular(math.min(width, height) * 0.16);
    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            data.heroAsset,
            fit: BoxFit.cover,
            cacheWidth: 720,
            errorBuilder: (context, error, stack) => const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xFF314C4A), Color(0xFF10201C)],
                ),
              ),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color(0x240A0C1E),
                  Color(0x000A0C1E),
                  Color(0x610A0C1E),
                ],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
          Padding(
            padding: _pad,
            child: Column(
              children: [
                _header(
                  heading: data.location,
                  sub: data.iqamaPhase
                      ? 'إقامة ${data.prayer.arabic}'
                      : 'الصلاة القادمة ${data.prayer.arabic}',
                  fontSize: _s(width * 0.046),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final colH = math.min(
                        height * 0.42,
                        constraints.maxHeight,
                      );
                      return Align(
                        alignment: Alignment.bottomCenter,
                        child: SizedBox(height: colH, child: _columns()),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _arcCard() {
    final heading = data.iqamaPhase
        ? 'إقامة ${data.prayer.arabic} $_timeShort $_ampm'
        : '${data.prayer.arabic} $_timeShort $_ampm';
    return _shell(
      Padding(
        padding: _pad,
        child: Column(
          children: [
            _header(
              heading: heading,
              sub: data.iqamaPhase ? 'عدّاد الإقامة' : 'الصلاة القادمة',
              fontSize: _s(width * 0.046),
            ),
            Expanded(
              child: _Arc(
                data: data,
                ring: ring,
                name: name,
                labelShadows: _autoShadows,
                contentScale: _scale,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _listCard() {
    final rows = <Widget>[];
    for (final p in obligatoryPrayers) {
      rows.add(Expanded(child: _listRow(p)));
      if (data.iqamaPhase && p == data.prayer && data.iqamaTime != null) {
        rows.add(Expanded(child: _iqamaRow()));
      }
    }
    return _shell(
      Padding(
        padding: _pad,
        child: Column(
          children: [
            _header(
              heading: 'اليوم',
              sub: data.location,
              fontSize: _s(width * 0.05),
            ),
            SizedBox(height: height * 0.04 * _scale),
            Expanded(child: Column(children: rows)),
          ],
        ),
      ),
    );
  }

  Widget _listRow(Prayer p) {
    final next = p == data.highlighted;
    final rowH = height / 7;
    final fontSize = math.min(width * 0.058, rowH * 0.54) * _scale;
    return Opacity(
      opacity: data.isDone(p) ? 0.42 : 1,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: height * 0.004 * _scale),
        padding: EdgeInsets.symmetric(horizontal: width * 0.05 * _scale),
        decoration: next
            ? BoxDecoration(
                color: ring.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(width * 0.045 * _scale),
              )
            : null,
        child: Row(
          children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _text(
                  p.arabic,
                  fontSize,
                  name,
                  weight: next ? FontWeight.w900 : FontWeight.w700,
                  align: TextAlign.start,
                ),
              ),
            ),
            if (next) ...[
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: width * 0.14),
                child: _text('القادمة', fontSize * 0.66, dim(count)),
              ),
              SizedBox(width: width * 0.035 * _scale),
            ],
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: width * 0.34),
              child: _timeText(
                data.times[p] ?? data.time,
                fontSize * 1.08,
                time,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iqamaRow() {
    final rowH = height / 7;
    final fontSize = math.min(width * 0.055, rowH * 0.52) * _scale;
    return Container(
      margin: EdgeInsets.symmetric(vertical: height * 0.006 * _scale),
      padding: EdgeInsets.symmetric(horizontal: width * 0.045 * _scale),
      decoration: BoxDecoration(
        color: ring.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(width * 0.045 * _scale),
      ),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _text(
                'الإقامة',
                fontSize,
                name,
                weight: FontWeight.w800,
                align: TextAlign.start,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width * 0.46),
            child: _text(
              data.countdownText,
              fontSize * 1.05,
              count,
              weight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }

  Widget _minimal() {
    final nameSize = math.min(width * 0.24, height * 0.52) * _scale;
    final subSize = math.min(width * 0.075, height * 0.17) * _scale;
    return _shell(
      Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: width * 0.05 * _scale),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _text(
                  data.prayer.arabic,
                  nameSize,
                  name,
                  family: _amiri,
                  shadows: _shadows,
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      text: '$_timeShort $_ampm',
                      children: [
                        TextSpan(
                          text: ' · ${data.chipLabel} ',
                          style: TextStyle(color: dim(time)),
                        ),
                        TextSpan(
                          text: data.countdownText,
                          style: TextStyle(color: count),
                        ),
                      ],
                    ),
                    maxLines: 1,
                    style: TextStyle(
                      fontFamily: _sans,
                      fontSize: subSize,
                      height: 1.2,
                      fontWeight: FontWeight.w800,
                      color: time,
                      shadows: _shadows,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// الوقت والتاريخ: a large ring around the Hijri date, the live clock, the
  /// next prayer line and the compact remaining time.
  Widget _timeDate() {
    final side = math.min(width, height);
    final hm = data.hijriDayMonthParts;
    return Center(
      child: SizedBox(
        width: side,
        height: side,
        child: _shell(
          Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _CircleProgressPainter(
                    color: ring,
                    progress: data.progress,
                    strokeScale: _scale,
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: side * 0.21,
                  vertical: side * 0.09,
                ),
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _text(
                          hm.day,
                          _s(side * 0.135),
                          date,
                          weight: FontWeight.w800,
                          shadows: _shadows,
                        ),
                        _text(
                          hm.month,
                          _s(side * 0.06),
                          dim(date),
                          weight: FontWeight.w600,
                          shadows: _shadows,
                        ),
                        SizedBox(height: side * 0.012 * _scale),
                        _timeText(
                          data.now,
                          _s(side * 0.175),
                          clock,
                          weight: FontWeight.w400,
                          shadows: _shadows,
                        ),
                        SizedBox(height: side * 0.01 * _scale),
                        _text(
                          '${data.prayer.arabic} ${_short(data.time)}',
                          _s(side * 0.072),
                          prayerLine,
                          shadows: _shadows,
                        ),
                        SizedBox(height: side * 0.008 * _scale),
                        _text(
                          data.compactRemaining,
                          _s(side * 0.064),
                          remaining,
                          shadows: _shadows,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          radius: side / 2,
        ),
      ),
    );
  }
}

/// The day as one arc: the five obligatory prayers sit on evenly spaced
/// nodes along a clean arch. Done prayers carry a check, the next prayer is
/// ringed, upcoming prayers are hollow, and the filled part of the arc grows
/// from prayer to prayer as the day moves on.
class _Arc extends StatelessWidget {
  const _Arc({
    required this.data,
    required this.ring,
    required this.name,
    required this.labelShadows,
    required this.contentScale,
  });

  final PrayerWidgetPreviewData data;
  final Color ring;
  final Color name;
  final List<Shadow>? labelShadows;
  final double contentScale;

  static const List<Prayer> _prayers = [
    Prayer.fajr,
    Prayer.dhuhr,
    Prayer.asr,
    Prayer.maghrib,
    Prayer.isha,
  ];

  /// Progress in prayer-node space: 0 at Fajr, .25 at Dhuhr, ... 1 at Isha.
  double _prayerProgress() {
    final times = [for (final p in _prayers) data.times[p]];
    if (times.any((t) => t == null)) return 0;
    final ms = [for (final t in times) t!.millisecondsSinceEpoch];
    final now = data.now.millisecondsSinceEpoch;
    if (now <= ms.first) return 0;
    if (now >= ms.last) return 1;
    for (var i = 0; i < ms.length - 1; i++) {
      if (now >= ms[i] && now < ms[i + 1]) {
        final span = ms[i + 1] - ms[i];
        final within = span <= 0 ? 0.0 : (now - ms[i]) / span;
        return (i + within.clamp(0.0, 1.0)) / (ms.length - 1);
      }
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final labelSize = math.min(w * 0.036, h * 0.15) * contentScale;
        final labelH = labelSize * 1.4;
        final labelTop = h - labelH - h * 0.01;
        final baseDotR = math.max(4.5, math.min(w * 0.022, h * 0.065));
        final dotR = math.max(3.2, baseDotR * contentScale);
        final outer = dotR * 2.05;
        // Outside 100%, give the highlighted ring headroom above the arc
        // and above the labels so nothing is clipped by the canvas.
        final baseline =
            labelTop -
            (contentScale == 1 ? h * 0.05 : math.max(h * 0.05, outer + 1));
        var top = h * 0.06;
        if (contentScale != 1) {
          top = math.min(
            math.max(top, outer + 2),
            math.max(h * 0.06, baseline - 4),
          );
        }
        final centre = Offset(w / 2, baseline);
        final radiusX = w * 0.4;
        final radiusY = math.max<double>(4, baseline - top);
        final progress = _prayerProgress();
        final ink = _contrastInk(ring);

        Offset node(int i) {
          final x = w * (i + 0.5) / _prayers.length;
          final ratio = ((x - centre.dx) / radiusX).clamp(-1.0, 1.0);
          final y = baseline - radiusY * math.sqrt(1 - ratio * ratio);
          return Offset(x, y);
        }

        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _ArcPainter(
                  centre: centre,
                  radiusX: radiusX,
                  radiusY: radiusY,
                  progress: progress,
                  points: [
                    for (var i = 0; i < _prayers.length; i++)
                      (
                        offset: node(i),
                        done: data.isDone(_prayers[i]),
                        next: _prayers[i] == data.highlighted,
                      ),
                  ],
                  ring: ring,
                  dim: name.withValues(alpha: 0.55),
                  ink: ink,
                  contentScale: contentScale,
                ),
              ),
            ),
            for (var i = 0; i < _prayers.length; i++)
              Positioned(
                left: w * i / _prayers.length,
                top: labelTop,
                width: w / _prayers.length,
                height: labelH,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _prayers[i].arabic,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: _sans,
                        fontSize: labelSize,
                        height: 1.2,
                        fontWeight: _prayers[i] == data.highlighted
                            ? FontWeight.w900
                            : FontWeight.w700,
                        color: _prayers[i] == data.highlighted
                            ? name
                            : data.isDone(_prayers[i])
                            ? ring.withValues(alpha: 0.9)
                            : name.withValues(alpha: 0.68),
                        shadows: labelShadows,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

Color _contrastInk(Color color) =>
    color.computeLuminance() > 0.55 ? const Color(0xFF14181A) : Colors.white;

class _ArcPainter extends CustomPainter {
  const _ArcPainter({
    required this.centre,
    required this.radiusX,
    required this.radiusY,
    required this.progress,
    required this.points,
    required this.ring,
    required this.dim,
    required this.ink,
    required this.contentScale,
  });

  final Offset centre;
  final double radiusX;
  final double radiusY;
  final double progress;
  final List<({Offset offset, bool done, bool next})> points;
  final Color ring;
  final Color dim;
  final Color ink;
  final double contentScale;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: centre,
      width: radiusX * 2,
      height: radiusY * 2,
    );
    final baseDotR = math.max(
      4.5,
      math.min(size.width * 0.022, size.height * 0.065),
    );
    final dotR = math.max(3.2, baseDotR * contentScale);
    final stroke = math.max<double>(
      2,
      math.max<double>(2.5, baseDotR * 0.45) * contentScale,
    );
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = ring.withValues(alpha: 0.22);
    final done = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = ring;
    canvas.drawArc(rect, math.pi, math.pi, false, track);
    if (progress > 0.002) {
      canvas.drawArc(
        rect,
        math.pi,
        math.pi * progress.clamp(0.0, 1.0),
        false,
        done,
      );
    }
    for (final point in points) {
      if (point.next) {
        canvas
          ..drawCircle(
            point.offset,
            dotR * 2.05,
            Paint()..color = ring.withValues(alpha: 0.18),
          )
          ..drawCircle(
            point.offset,
            dotR * 1.55,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke * 0.8
              ..color = ring.withValues(alpha: 0.65),
          )
          ..drawCircle(point.offset, dotR, Paint()..color = ring);
      } else if (point.done) {
        canvas.drawCircle(point.offset, dotR, Paint()..color = ring);
        final check = Path()
          ..moveTo(point.offset.dx - dotR * 0.46, point.offset.dy)
          ..lineTo(point.offset.dx - dotR * 0.08, point.offset.dy + dotR * 0.38)
          ..lineTo(
            point.offset.dx + dotR * 0.50,
            point.offset.dy - dotR * 0.38,
          );
        canvas.drawPath(
          check,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = math.max(1.4, dotR * 0.32)
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..color = ink,
        );
      } else {
        canvas
          ..drawCircle(
            point.offset,
            dotR,
            Paint()..color = ring.withValues(alpha: 0.10),
          )
          ..drawCircle(
            point.offset,
            dotR,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = stroke * 0.78
              ..color = dim,
          );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _ArcPainter old) =>
      old.progress != progress ||
      old.ring != ring ||
      old.dim != dim ||
      old.ink != ink ||
      old.centre != centre ||
      old.radiusX != radiusX ||
      old.radiusY != radiusY ||
      old.contentScale != contentScale;
}

class _CircleProgressPainter extends CustomPainter {
  const _CircleProgressPainter({
    required this.color,
    required this.progress,
    this.strokeScale = 1,
  });
  final Color color;
  final double progress;
  final double strokeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final side = size.shortestSide;
    final strokeWidth = side * 0.05 * strokeScale.clamp(0.7, 1.6);
    final radius = math.min(side * 0.41, side * 0.47 - strokeWidth / 2);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.34);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawCircle(centre, radius, track);
    if (progress > 0.002) {
      canvas.drawArc(
        Rect.fromCircle(center: centre, radius: radius),
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        arc,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CircleProgressPainter old) =>
      old.color != color ||
      old.progress != progress ||
      old.strokeScale != strokeScale;
}
