import 'dart:math' as math;

import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

const String _sans = 'IBM Plex Sans Arabic';
const String _amiri = 'Amiri';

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
  static Size sizeFor(PrayerWidgetFamily family, PrayerWidgetSize size) {
    return switch (family) {
      PrayerWidgetFamily.circular => Size.square(switch (size) {
        PrayerWidgetSize.small => 120.0,
        PrayerWidgetSize.medium => 150.0,
        PrayerWidgetSize.large => 175.0,
      }),
      PrayerWidgetFamily.glassBar => const Size(340, 76),
      PrayerWidgetFamily.gridImage => switch (size) {
        PrayerWidgetSize.large => const Size(340, 240),
        _ => const Size(340, 170),
      },
      PrayerWidgetFamily.grid => const Size(340, 170),
      PrayerWidgetFamily.arc => switch (size) {
        PrayerWidgetSize.large => const Size(340, 240),
        _ => const Size(340, 185),
      },
      PrayerWidgetFamily.list => switch (size) {
        PrayerWidgetSize.small => const Size(175, 255),
        PrayerWidgetSize.medium => const Size(255, 255),
        PrayerWidgetSize.large => const Size(340, 255),
      },
      PrayerWidgetFamily.minimal => switch (size) {
        PrayerWidgetSize.small => const Size(250, 120),
        PrayerWidgetSize.medium => const Size(190, 175),
        PrayerWidgetSize.large => const Size(250, 175),
      },
      PrayerWidgetFamily.date => const Size(340, 170),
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
    final shape = sizeFor(config.family, config.size);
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
  PrayerWidgetBackgroundMode get mode => config.effectiveBackgroundMode;

  static Color dim(Color c) => c.withValues(alpha: 0.68);
  static Color faint(Color c) => c.withValues(alpha: 0.34);
  static Color on(Color c) =>
      c.computeLuminance() > 0.55 ? const Color(0xFF14181A) : Colors.white;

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
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// A time with its small ص/م suffix, as one fitted line.
  Widget _timeText(DateTime t, double size, Color color) {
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
          fontWeight: FontWeight.w800,
          color: color,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  /// The background the member chose, wrapped around [child]. Transparent
  /// paints nothing at all — the wallpaper shows through.
  Widget _shell(Widget child, {double? radius}) {
    final r = radius ?? math.min(width, height) * 0.16;
    final border = BorderRadius.circular(r);
    final darkInk = title.computeLuminance() < 0.3;
    final (Color? fill, Color? edge) = switch (mode) {
      PrayerWidgetBackgroundMode.transparent => (null, null),
      PrayerWidgetBackgroundMode.glass => (
        Colors.white.withValues(alpha: darkInk ? 0.42 : 0.13),
        (darkInk ? Colors.black : Colors.white).withValues(
          alpha: darkInk ? 0.16 : 0.24,
        ),
      ),
      PrayerWidgetBackgroundMode.dark => (
        Color(config.backgroundColor).withValues(alpha: config.opacity),
        Colors.white.withValues(alpha: 0.16),
      ),
      PrayerWidgetBackgroundMode.light => (
        Colors.white.withValues(alpha: 0.88),
        Colors.black.withValues(alpha: 0.08),
      ),
    };
    if (fill == null) return child;
    return Container(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: border,
        border: Border.all(color: edge!),
      ),
      child: ClipRRect(borderRadius: border, child: child),
    );
  }

  EdgeInsets get _pad =>
      EdgeInsets.symmetric(horizontal: width * 0.055, vertical: height * 0.09);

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
        SizedBox(width: width * 0.03),
        Flexible(child: _chip(fontSize * 0.82)),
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
      PrayerWidgetFamily.date => _dateCard(),
    };
  }

  Widget _circular() {
    final side = math.min(width, height);
    final inner = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _text(data.countdownText, side * 0.115, count, weight: FontWeight.w800),
        _text(data.countdownLabel, side * 0.056, dim(count)),
        _text(data.prayer.arabic, side * 0.2, name, family: _amiri),
        _timeText(data.time, side * 0.125, time),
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
                  ),
                ),
              ),
              // Central 66% safe area: nothing touches the ring.
              Padding(
                padding: EdgeInsets.all(side * 0.17),
                child: Center(child: inner),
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
        padding: EdgeInsets.symmetric(horizontal: width * 0.06),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: _text(label, h * 0.2, dim(title)),
                  ),
                  Row(
                    children: [
                      Flexible(
                        child: _text(
                          data.prayer.arabic,
                          h * 0.4,
                          name,
                          weight: FontWeight.w900,
                        ),
                      ),
                      SizedBox(width: width * 0.03),
                      Flexible(child: _timeText(data.time, h * 0.36, time)),
                    ],
                  ),
                ],
              ),
            ),
            SizedBox(width: width * 0.04),
            Flexible(
              child: Container(
                padding: EdgeInsets.symmetric(
                  horizontal: h * 0.28,
                  vertical: h * 0.12,
                ),
                decoration: BoxDecoration(
                  color: count,
                  borderRadius: BorderRadius.circular(h),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _text(
                      data.chipLabel,
                      h * 0.18,
                      on(count).withValues(alpha: 0.75),
                    ),
                    _text(
                      data.countdownText,
                      h * 0.34,
                      on(count),
                      weight: FontWeight.w900,
                    ),
                  ],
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
    final nameSize = width * 0.039;
    final timeSize = width * 0.047;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final p in obligatoryPrayers)
          Expanded(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: width * 0.006),
              child: Opacity(
                opacity: data.isDone(p) ? 0.45 : 1,
                child: Container(
                  decoration: p == data.highlighted
                      ? BoxDecoration(
                          color: ring,
                          borderRadius: BorderRadius.circular(width * 0.04),
                        )
                      : null,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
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
              fontSize: width * 0.046,
            ),
            SizedBox(height: height * 0.06),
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
                  Color(0x570A0C1E),
                  Color(0x140A0C1E),
                  Color(0x9E0A0C1E),
                ],
                stops: [0, 0.45, 1],
              ),
            ),
          ),
          if (mode == PrayerWidgetBackgroundMode.glass)
            ColoredBox(color: Colors.white.withValues(alpha: 0.1))
          else if (mode == PrayerWidgetBackgroundMode.dark)
            ColoredBox(
              color: Color(config.backgroundColor)
                  .withValues(alpha: config.opacity * 0.35),
            )
          else if (mode == PrayerWidgetBackgroundMode.light)
            ColoredBox(color: Colors.white.withValues(alpha: 0.55)),
          Padding(
            padding: _pad,
            child: Column(
              children: [
                _header(
                  heading: data.location,
                  sub: data.iqamaPhase
                      ? 'إقامة ${data.prayer.arabic}'
                      : 'الصلاة القادمة ${data.prayer.arabic}',
                  fontSize: width * 0.046,
                ),
                const Spacer(),
                SizedBox(height: height * 0.42, child: _columns()),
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
              fontSize: width * 0.046,
            ),
            Expanded(
              child: _Arc(data: data, ring: ring, name: name),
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
              fontSize: width * 0.05,
            ),
            SizedBox(height: height * 0.04),
            Expanded(child: Column(children: rows)),
          ],
        ),
      ),
    );
  }

  Widget _statusCircle(Prayer p, double size) {
    final done = data.isDone(p);
    final next = p == data.highlighted;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: done ? ring : null,
        border: Border.all(
          color: next ? on(ring) : faint(name),
          width: size * 0.1,
        ),
      ),
      child: done
          ? Icon(LucideIcons.check, size: size * 0.66, color: on(ring))
          : next
          ? Center(
              child: Container(
                width: size * 0.34,
                height: size * 0.34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: on(ring),
                ),
              ),
            )
          : null,
    );
  }

  Widget _listRow(Prayer p) {
    final next = p == data.highlighted;
    final rowH = height / 7;
    final fontSize = math.min(width * 0.055, rowH * 0.52);
    final ink = next ? on(ring) : name;
    return Opacity(
      opacity: data.isDone(p) ? 0.5 : 1,
      child: Container(
        margin: EdgeInsets.symmetric(vertical: height * 0.006),
        padding: EdgeInsets.symmetric(horizontal: width * 0.045),
        decoration: next
            ? BoxDecoration(
                color: ring,
                borderRadius: BorderRadius.circular(width * 0.045),
              )
            : null,
        child: Row(
          children: [
            _statusCircle(p, fontSize * 1.25),
            SizedBox(width: width * 0.035),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _text(
                  p.arabic,
                  fontSize,
                  ink,
                  weight: FontWeight.w800,
                  align: TextAlign.start,
                ),
              ),
            ),
            Flexible(
              child: _timeText(
                data.times[p] ?? data.time,
                fontSize * 1.05,
                next ? on(ring) : time,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _iqamaRow() {
    final rowH = height / 7;
    final fontSize = math.min(width * 0.055, rowH * 0.52);
    return Container(
      margin: EdgeInsets.symmetric(vertical: height * 0.006),
      padding: EdgeInsets.symmetric(horizontal: width * 0.045),
      decoration: BoxDecoration(
        color: ring.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(width * 0.045),
      ),
      child: Row(
        children: [
          Icon(LucideIcons.clock, size: fontSize * 1.25, color: count),
          SizedBox(width: width * 0.035),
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
          Flexible(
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
    final nameSize = math.min(width * 0.24, height * 0.52);
    final subSize = math.min(width * 0.075, height * 0.17);
    return _shell(
      Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: width * 0.05),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _text(data.prayer.arabic, nameSize, name, family: _amiri),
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
                      TextSpan(text: data.countdownText),
                    ],
                  ),
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: _sans,
                    fontSize: subSize,
                    height: 1.2,
                    fontWeight: FontWeight.w800,
                    color: time,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateCard() {
    return _shell(
      Center(
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: width * 0.06),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _text(
                data.weekdayLabel,
                math.min(width * 0.135, height * 0.42),
                name,
                family: _amiri,
              ),
              _text(
                data.dateLine,
                math.min(width * 0.042, height * 0.14),
                title.withValues(alpha: 0.85),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The day as one arc: each of the six times is a point on the sun's path,
/// the elapsed part is filled, the next prayer glows.
class _Arc extends StatelessWidget {
  const _Arc({required this.data, required this.ring, required this.name});

  final PrayerWidgetPreviewData data;
  final Color ring;
  final Color name;

  static const List<Prayer> _points = [
    Prayer.fajr,
    Prayer.sunrise,
    Prayer.dhuhr,
    Prayer.asr,
    Prayer.maghrib,
    Prayer.isha,
  ];

  double _fraction(DateTime t) {
    final start = data.times[Prayer.fajr];
    final end = data.times[Prayer.isha];
    if (start == null || end == null) return 0;
    final total = end.difference(start).inSeconds;
    if (total <= 0) return 0;
    return (t.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        // An ellipse, not a circle: the wide card's arc spans the full
        // width so the six labels never crowd each other at the ends.
        final radiusX = w * 0.44;
        final radiusY = h * 0.8;
        final centre = Offset(w / 2, h * 0.86);
        Offset point(double fraction) {
          final angle = math.pi * fraction;
          return Offset(
            centre.dx - radiusX * math.cos(angle),
            centre.dy - radiusY * math.sin(angle),
          );
        }

        final labelSize = math.min(w * 0.038, h * 0.13);
        final labelW = w * 0.17;
        return Stack(
          children: [
            Positioned.fill(
              child: CustomPaint(
                painter: _ArcPainter(
                  centre: centre,
                  radiusX: radiusX,
                  radiusY: radiusY,
                  nowFraction: _fraction(data.now),
                  points: [
                    for (final p in _points)
                      (
                        offset: point(_fraction(data.times[p] ?? data.now)),
                        done: data.isDone(p),
                        next: p == data.highlighted,
                      ),
                  ],
                  ring: ring,
                  dim: name.withValues(alpha: 0.68),
                ),
              ),
            ),
            for (final p in _points)
              Positioned(
                left:
                    (point(_fraction(data.times[p] ?? data.now)).dx -
                            labelW / 2)
                        .clamp(0.0, math.max(0, w - labelW).toDouble()),
                top:
                    (point(_fraction(data.times[p] ?? data.now)).dy +
                            (p == Prayer.sunrise
                                ? -labelSize * 1.9
                                : labelSize * 0.7))
                        .clamp(
                          0.0,
                          math.max(0, h - labelSize * 1.5).toDouble(),
                        ),
                width: labelW,
                child: Text(
                  p.arabic,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: _sans,
                    fontSize: labelSize,
                    height: 1.2,
                    fontWeight: p == data.highlighted
                        ? FontWeight.w900
                        : FontWeight.w700,
                    color: p == data.highlighted
                        ? name
                        : name.withValues(alpha: 0.68),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter({
    required this.centre,
    required this.radiusX,
    required this.radiusY,
    required this.nowFraction,
    required this.points,
    required this.ring,
    required this.dim,
  });

  final Offset centre;
  final double radiusX;
  final double radiusY;
  final double nowFraction;
  final List<({Offset offset, bool done, bool next})> points;
  final Color ring;
  final Color dim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCenter(
      center: centre,
      width: radiusX * 2,
      height: radiusY * 2,
    );
    final stroke = math.max(2, radiusY * 0.025).toDouble();
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = ring.withValues(alpha: 0.34);
    final done = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = ring;
    canvas.drawArc(rect, math.pi, math.pi, false, track);
    if (nowFraction > 0.002) {
      canvas.drawArc(rect, math.pi, math.pi * nowFraction, false, done);
    }
    final dotR = math.max(3, radiusY * 0.045).toDouble();
    for (final point in points) {
      if (point.next) {
        canvas.drawCircle(
          point.offset,
          dotR * 2.1,
          Paint()..color = ring.withValues(alpha: 0.3),
        );
      }
      final fill = (point.done || point.next) ? ring : Colors.transparent;
      canvas
        ..drawCircle(point.offset, dotR, Paint()..color = fill)
        ..drawCircle(
          point.offset,
          dotR,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = stroke * 0.8
            ..color = (point.done || point.next) ? ring : dim,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _ArcPainter old) =>
      old.nowFraction != nowFraction ||
      old.ring != ring ||
      old.dim != dim ||
      old.centre != centre ||
      old.radiusX != radiusX ||
      old.radiusY != radiusY;
}

class _CircleProgressPainter extends CustomPainter {
  const _CircleProgressPainter({required this.color, required this.progress});
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final side = size.shortestSide;
    final radius = side * 0.465;
    final stroke = side * 0.0275;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.34);
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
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
      old.color != color || old.progress != progress;
}
