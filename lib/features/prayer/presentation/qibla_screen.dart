import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Qibla compass UI driven by the compass heading stream: the native
/// rotation-vector stream, smoothed and true-north corrected. When the stream
/// emits null (no sensor) the dial stays fixed and says so plainly — never
/// fake movement.
class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key, required this.controller});
  final PrayerController controller;

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen> {
  bool _wasAligned = false;

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final qibla = qiblaFrom(c.settings.latitude, c.settings.longitude);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final accent = dark ? PrayerColors.gold : PrayerColors.emerald;

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(LucideIcons.arrowRight),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'القبلة',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: StreamBuilder<double?>(
        stream: c.compass.headingDegrees,
        builder: (context, snapshot) {
          final heading = snapshot.data;
          final hasSensor = heading != null;
          // Rotation of the dial so the qibla marker points the right way.
          final dialTurns = hasSensor ? -heading / 360 : 0.0;
          final diff = hasSensor
              ? ((qibla.bearingDegrees - heading + 540) % 360) - 180
              : 180.0;
          final aligned = hasSensor && diff.abs() <= 3;
          if (aligned && !_wasAligned) {
            unawaited(HapticFeedback.selectionClick());
          }
          _wasAligned = aligned;

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            children: [
              Text(
                c.settings.locationLabel,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${qibla.bearingDegrees.round()}°',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
              Text(
                'إلى مكة المكرمة · ${qibla.distanceKm.round()} كم',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface
                      .withValues(alpha: 0.65),
                ),
              ),
              const SizedBox(height: 26),
              Center(
                child: SizedBox(
                  width: 290,
                  height: 290,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      AnimatedRotation(
                        turns: dialTurns,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOut,
                        child: CustomPaint(
                          size: const Size(290, 290),
                          painter: _DialPainter(
                            qiblaBearing: qibla.bearingDegrees,
                            accent: accent,
                            tickColor: Theme.of(context).colorScheme.onSurface
                                .withValues(alpha: 0.35),
                            aligned: aligned,
                          ),
                        ),
                      ),
                      Icon(
                        LucideIcons.navigation,
                        size: 34,
                        color: aligned
                            ? accent
                            : Theme.of(context).colorScheme.onSurface
                                  .withValues(alpha: 0.5),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              if (aligned)
                Text(
                  'أنت باتجاه القبلة',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: accent,
                  ),
                )
              else if (hasSensor)
                Text(
                  diff > 0
                      ? 'أدر الهاتف يميناً ${diff.abs().round()}°'
                      : 'أدر الهاتف يساراً ${diff.abs().round()}°',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                )
              else
                const Text(
                  'حساس البوصلة غير متاح على هذا الجهاز — '
                  'اتجاه القبلة الثابت بالأعلى',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 15),
                ),
              const SizedBox(height: 14),
              StreamBuilder<double>(
                stream: c.compass.accuracyDegrees,
                builder: (context, acc) {
                  if (!hasSensor || (acc.data ?? 0) <= 15) {
                    return const SizedBox.shrink();
                  }
                  return const Text(
                    'حرّك الهاتف على شكل 8 لمعايرة البوصلة',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14),
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({
    required this.qiblaBearing,
    required this.accent,
    required this.tickColor,
    required this.aligned,
  });
  final double qiblaBearing;
  final Color accent;
  final Color tickColor;
  final bool aligned;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 6;
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = tickColor.withValues(alpha: 0.5);
    canvas.drawCircle(centre, radius, ring);

    for (var deg = 0; deg < 360; deg += 6) {
      final major = deg % 30 == 0;
      final a = (deg - 90) * math.pi / 180;
      final inner = radius - (major ? 16 : 9);
      final p1 = centre + Offset(math.cos(a) * inner, math.sin(a) * inner);
      final p2 = centre + Offset(math.cos(a) * radius, math.sin(a) * radius);
      canvas.drawLine(
        p1,
        p2,
        Paint()
          ..strokeWidth = major ? 2 : 1
          ..color = tickColor,
      );
    }

    // Cardinal letters.
    const cardinals = {0: 'ش', 90: 'ق', 180: 'ج', 270: 'غ'};
    cardinals.forEach((deg, label) {
      final a = (deg - 90) * math.pi / 180;
      final pos =
          centre +
          Offset(math.cos(a) * (radius - 34), math.sin(a) * (radius - 34));
      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: tickColor,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    });

    // Kaaba marker at the qibla bearing.
    final a = (qiblaBearing - 90) * math.pi / 180;
    final marker =
        centre +
        Offset(math.cos(a) * (radius - 34), math.sin(a) * (radius - 34));
    // White core dot inside the marker (no emoji anywhere in the design).
    canvas
      ..drawCircle(marker, aligned ? 17 : 14, Paint()..color = accent)
      ..drawCircle(marker, 5, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_DialPainter old) =>
      old.qiblaBearing != qiblaBearing ||
      old.aligned != aligned ||
      old.accent != accent;
}
