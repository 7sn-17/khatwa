import 'dart:math' as math;

import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Renders the exact visual design of a home-screen widget inside the app so
/// the gallery preview and the widgets themselves cannot drift apart.
///
/// The native layouts in `tool/android_assets/res/layout/widget_*.xml` mirror
/// the same composition, colours, typography and sizes.
class PrayerWidgetPreview extends StatelessWidget {
  const PrayerWidgetPreview({
    required this.controller,
    required this.config,
    super.key,
  });

  final PrayerController controller;
  final PrayerWidgetConfig config;

  static Size sizeFor(PrayerWidgetFamily family, PrayerWidgetSize size) {
    switch (family) {
      case PrayerWidgetFamily.circular:
        final side = switch (size) {
          PrayerWidgetSize.small => 105.0,
          PrayerWidgetSize.medium => 135.0,
          PrayerWidgetSize.large => 175.0,
        };
        return Size.square(side);
      case PrayerWidgetFamily.minimal:
        return switch (size) {
          PrayerWidgetSize.small => const Size(120, 110),
          PrayerWidgetSize.medium => const Size(180, 130),
          PrayerWidgetSize.large => const Size(250, 165),
        };
      case PrayerWidgetFamily.gridImage:
      case PrayerWidgetFamily.grid:
        return switch (size) {
          PrayerWidgetSize.small => const Size(150, 118),
          PrayerWidgetSize.medium => const Size(210, 140),
          PrayerWidgetSize.large => const Size(280, 170),
        };
      case PrayerWidgetFamily.list:
        return switch (size) {
          PrayerWidgetSize.small => const Size(150, 126),
          PrayerWidgetSize.medium => const Size(210, 148),
          PrayerWidgetSize.large => const Size(280, 178),
        };
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = controller.now;
    final times = controller.today;
    Prayer? active;
    for (final p in obligatoryPrayers) {
      if (!times[p].isAfter(now)) active = p;
    }
    final iqamaMinutes = active == null
        ? 0
        : controller.iqamaMinutesFor(active);
    final iqamaAt = active == null || iqamaMinutes <= 0
        ? null
        : times[active].add(Duration(minutes: iqamaMinutes));
    final iqamaPhase =
        active != null &&
        iqamaAt != null &&
        now.isBefore(iqamaAt) &&
        !now.isBefore(times[active]);
    final next = controller.next;
    final target = iqamaPhase ? iqamaAt : next.time;
    final displayPrayer = iqamaPhase ? active : next.prayer;
    final displayTime = iqamaPhase ? times[active] : next.time;
    final countdown = target.difference(now);
    final progress = iqamaPhase
        ? (now.difference(times[active]).inMilliseconds /
                  Duration(minutes: iqamaMinutes).inMilliseconds)
              .clamp(0.0, 1.0)
        : _periodProgress(now, next);
    final shape = sizeFor(config.family, config.size);
    return DefaultTextStyle(
      style: const TextStyle(decoration: TextDecoration.none),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: switch (config.family) {
          PrayerWidgetFamily.circular => _circular(
            shape.shortestSide,
            displayPrayer,
            displayTime,
            countdown,
            progress,
          ),
          PrayerWidgetFamily.minimal => _minimal(
            shape,
            displayPrayer,
            displayTime,
            countdown,
            progress,
          ),
          PrayerWidgetFamily.gridImage ||
          PrayerWidgetFamily.grid ||
          PrayerWidgetFamily.list => _timesCard(
            shape,
            active,
            iqamaPhase,
            next,
            countdown,
          ),
        },
      ),
    );
  }

  double _periodProgress(
    DateTime now,
    ({Prayer prayer, DateTime time, DateTime periodStart}) next,
  ) {
    final start = next.periodStart;
    final total = next.time.difference(start).inSeconds;
    if (total <= 0) return 0;
    return (now.difference(start).inSeconds / total).clamp(0.0, 1.0);
  }

  Widget _circular(
    double side,
    Prayer prayer,
    DateTime time,
    Duration countdown,
    double progress,
  ) {
    final small = config.size == PrayerWidgetSize.small;
    final large = config.size == PrayerWidgetSize.large;
    final countdownSize = small ? 8.5 : (large ? 13.0 : 11.0);
    final nameSize = small ? 14.0 : (large ? 26.0 : 20.0);
    final timeSize = small ? 17.0 : (large ? 32.0 : 25.0);
    return SizedBox(
      width: side,
      height: side,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _WidgetDialPainter(
                color: Color(config.ringColor),
                progress: progress,
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.all(side * 0.15),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: Text(
                      formatCountdown(countdown),
                      maxLines: 1,
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: countdownSize,
                        height: 1,
                        fontWeight: FontWeight.w700,
                        color: Color(config.countdownColor),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        prayer.arabic,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Amiri',
                          fontSize: nameSize,
                          height: 1,
                          fontWeight: FontWeight.w700,
                          color: Color(config.nameColor),
                        ),
                      ),
                      SizedBox(height: small ? 1 : 2),
                      Text(
                        PrayerWidgetService.formatTimeShort(time),
                        maxLines: 1,
                        style: TextStyle(
                          fontFamily: 'IBM Plex Sans Arabic',
                          fontSize: timeSize,
                          height: 1,
                          fontWeight: FontWeight.w700,
                          color: Color(config.timeColor),
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel({
    required Widget child,
    EdgeInsets? padding,
    double radius = 26,
  }) {
    final bg = Color(config.backgroundColor);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: ColoredBox(
        color: bg.withValues(alpha: config.opacity),
        child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
      ),
    );
  }

  Widget _minimal(
    Size shape,
    Prayer prayer,
    DateTime time,
    Duration countdown,
    double progress,
  ) {
    final small = config.size == PrayerWidgetSize.small;
    final large = config.size == PrayerWidgetSize.large;
    final pad = small ? 8.0 : (large ? 15.0 : 11.0);
    return SizedBox.fromSize(
      size: shape,
      child: _panel(
        padding: EdgeInsets.all(pad),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              controller.settings.locationLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: small ? 8.0 : (large ? 11.5 : 9.5),
                height: 1.1,
                color: Color(config.titleColor),
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: small ? 1 : 2),
            Text(
              'الصلاة القادمة',
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: small ? 7.8 : (large ? 10.0 : 9.0),
                height: 1.1,
                color: Color(config.ringColor),
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: small ? 1 : 2),
            Text(
              prayer.arabic,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Amiri',
                fontSize: small ? 14.0 : (large ? 26.0 : 19.0),
                height: 1.05,
                fontWeight: FontWeight.w700,
                color: Color(config.nameColor),
              ),
            ),
            Text(
              PrayerWidgetService.formatTimeShort(time),
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: small ? 19.0 : (large ? 34.0 : 26.0),
                height: 1,
                fontWeight: FontWeight.w700,
                color: Color(config.timeColor),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(height: small ? 1 : 3),
            Text(
              formatCountdown(countdown),
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: small ? 8.5 : (large ? 12.0 : 10.0),
                height: 1,
                fontWeight: FontWeight.w700,
                color: Color(config.countdownColor),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            SizedBox(height: small ? 3 : 5),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: small ? 3.0 : (large ? 5.0 : 4.0),
                backgroundColor: Color(config.ringColor)
                    .withValues(alpha: 0.18),
                valueColor: AlwaysStoppedAnimation(Color(config.ringColor)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _timesCard(
    Size shape,
    Prayer? active,
    bool iqamaPhase,
    ({Prayer prayer, DateTime time, DateTime periodStart}) next,
    Duration countdown,
  ) {
    final small = config.size == PrayerWidgetSize.small;
    final large = config.size == PrayerWidgetSize.large;
    final pad = small ? 9.0 : (large ? 15.0 : 12.0);
    final times = controller.today;
    final shownNext = iqamaPhase
        ? active
        : (!next.time.isAfter(times[Prayer.isha]) ? next.prayer : null);
    final rows = <Widget>[];
    for (final p in obligatoryPrayers) {
      final highlighted = p == shownNext;
      final nameColor = highlighted
          ? Color(config.ringColor)
          : Color(config.nameColor);
      final timeColor = highlighted
          ? Color(config.ringColor)
          : Color(config.timeColor);
      if (config.family == PrayerWidgetFamily.list) {
        rows.add(
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    p.arabic,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: 'Amiri',
                      fontSize: small ? 11 : (large ? 17 : 14),
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: nameColor,
                    ),
                  ),
                ),
                Text(
                  PrayerWidgetService.formatTimeShort(times[p]),
                  maxLines: 1,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: small ? 11 : (large ? 18 : 15),
                    height: 1,
                    fontWeight: FontWeight.w700,
                    color: timeColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        );
      }
    }
    Widget body;
    if (config.family == PrayerWidgetFamily.list) {
      body = Column(children: rows);
    } else {
      Widget cell(Prayer p) {
        final highlighted = p == shownNext;
        return Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                p.arabic,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Amiri',
                  fontSize: small ? 9 : (large ? 15 : 12),
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: highlighted
                      ? Color(config.ringColor)
                      : Color(config.nameColor),
                ),
              ),
              const SizedBox(height: 1),
              Text(
                PrayerWidgetService.formatTimeShort(times[p]),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: small ? 12 : (large ? 23 : 17),
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: highlighted
                      ? Color(config.ringColor)
                      : Color(config.timeColor),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );
      }

      body = Column(
        children: [
          for (var i = 0; i < 5; i += 2)
            Expanded(
              child: Row(
                children: [
                  cell(obligatoryPrayers[i]),
                  if (i + 1 < 5)
                    cell(obligatoryPrayers[i + 1])
                  else
                    const Expanded(child: SizedBox.shrink()),
                ],
              ),
            ),
        ],
      );
    }
    final card = _panel(
      padding: EdgeInsets.all(pad),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  controller.settings.locationLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'IBM Plex Sans Arabic',
                    fontSize: small ? 8.0 : (large ? 11.0 : 9.5),
                    height: 1,
                    color: Color(config.titleColor),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                formatCountdown(countdown),
                maxLines: 1,
                style: TextStyle(
                  fontFamily: 'IBM Plex Sans Arabic',
                  fontSize: small ? 8.5 : (large ? 11.5 : 10.0),
                  height: 1,
                  fontWeight: FontWeight.w700,
                  color: Color(config.countdownColor),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          SizedBox(height: small ? 3 : 5),
          Expanded(child: body),
        ],
      ),
    );
    return SizedBox.fromSize(
      size: shape,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (config.family == PrayerWidgetFamily.gridImage)
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Image.asset(
                controller.heroAsset,
                fit: BoxFit.cover,
                cacheWidth: 600,
              ),
            ),
          card,
        ],
      ),
    );
  }
}

class _WidgetDialPainter extends CustomPainter {
  const _WidgetDialPainter({required this.color, required this.progress});
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = size.center(Offset.zero);
    final radius = size.shortestSide * (218 / 512);
    final stroke = size.shortestSide * (16 / 512);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 55 / 255);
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
  bool shouldRepaint(covariant _WidgetDialPainter old) =>
      old.color != color || old.progress != progress;
}
