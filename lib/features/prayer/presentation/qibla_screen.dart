import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/application/prayer_controller.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A professional qibla compass.
///
/// The heading is damped on this side with a small exponential filter driven by
/// a [Ticker], so a noisy rotation-vector sensor cannot make the needle jitter
/// or lag behind the hand. The cardinal letters are painted **upright** at
/// their current positions (they move with the dial but never rotate upside-
/// down),
/// the needle always points from the phone's centre to the Kaaba bearing, and a
/// gold marker sits at that bearing on the rim.
class QiblaScreen extends StatefulWidget {
  const QiblaScreen({super.key, required this.controller});

  final PrayerController controller;

  @override
  State<QiblaScreen> createState() => _QiblaScreenState();
}

class _QiblaScreenState extends State<QiblaScreen>
    with SingleTickerProviderStateMixin {
  StreamSubscription<double?>? _headingSub;
  StreamSubscription<double>? _accuracySub;
  late final Ticker _ticker;
  final ValueNotifier<int> _paint = ValueNotifier<int>(0);

  double? _target;
  double _display = 0;
  double _accuracy = 0;
  bool _hasSensor = false;
  bool _aligned = false;
  bool _wasAligned = false;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _ticker = createTicker(_onTick);
    _headingSub = widget.controller.compass.headingDegrees.listen(
      (heading) {
        if (!mounted) return;
        if (heading == null) {
          _hasSensor = false;
          _target = null;
          _ticker.stop();
          _paint.value++;
          if (_aligned) setState(() => _aligned = false);
          return;
        }
        _hasSensor = true;
        _target = _wrap(heading);
        if (!_ticker.isActive) {
          _lastTick = Duration.zero;
          _ticker.start();
        }
      },
      onError: (Object _) {
        if (!mounted) return;
        _hasSensor = false;
        _target = null;
        _ticker.stop();
        _paint.value++;
        if (_aligned) setState(() => _aligned = false);
      },
    );
    _accuracySub = widget.controller.compass.accuracyDegrees.listen((value) {
      if (!mounted) return;
      final next = value.isFinite ? value : 0.0;
      if (next != _accuracy) setState(() => _accuracy = next);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    unawaited(_headingSub?.cancel());
    unawaited(_accuracySub?.cancel());
    _ticker.dispose();
    _paint.dispose();
    super.dispose();
  }

  static double _wrap(double degrees) => (degrees % 360 + 360) % 360;

  void _onTick(Duration elapsed) {
    final target = _target;
    if (target == null) return;
    final dt = _lastTick == Duration.zero
        ? 1 / 60
        : (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final delta = ((target - _display + 540) % 360) - 180;
    // Time-constant smoothing: frame-rate independent, quick enough to feel
    // direct, slow enough to swallow sensor noise. τ ≈ 90 ms.
    final alpha = 1 - math.exp(-dt.clamp(0.001, 0.05) / 0.09);
    _display = _wrap(_display + delta * alpha);
    _paint.value++;

    final qibla = qiblaFrom(
      widget.controller.settings.latitude,
      widget.controller.settings.longitude,
    );
    final diff = ((qibla.bearingDegrees - _display + 540) % 360) - 180;
    final aligned = diff.abs() <= 3;
    if (aligned != _aligned) {
      setState(() => _aligned = aligned);
      if (aligned && !_wasAligned) {
        unawaited(HapticFeedback.mediumImpact());
      }
    }
    _wasAligned = aligned;
    if (delta.abs() < 0.03) {
      _display = target;
      _paint.value++;
      _ticker.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final c = widget.controller;
    final qibla = qiblaFrom(c.settings.latitude, c.settings.longitude);
    final lowAccuracy = _hasSensor && _accuracy > 15;
    final diff = _hasSensor
        ? ((qibla.bearingDegrees - _display + 540) % 360) - 180
        : 180.0;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        leading: IconButton(
          icon: Icon(LucideIcons.arrowRight, color: t.ink),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          'القبلة',
          style: TextStyle(fontWeight: FontWeight.w700, color: t.ink),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
        children: [
          Text(
            c.settings.locationLabel,
            textAlign: TextAlign.center,
            style: TextStyle(color: t.muted, fontSize: 14),
          ),
          const SizedBox(height: 4),
          Text(
            '${qibla.bearingDegrees.round()}°',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w800,
              color: t.pri,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
          Text(
            'إلى مكة المكرمة · ${qibla.distanceKm.round()} كم',
            textAlign: TextAlign.center,
            style: TextStyle(color: t.muted, fontSize: 14),
          ),
          const SizedBox(height: 24),
          LayoutBuilder(
            builder: (context, constraints) {
              final size = math.min<double>(constraints.maxWidth - 8, 320);
              return Center(
                child: SizedBox(
                  width: size,
                  height: size,
                  child: CustomPaint(
                    painter: _QiblaDialPainter(
                      heading: _display,
                      qiblaBearing: qibla.bearingDegrees,
                      aligned: _aligned,
                      hasSensor: _hasSensor,
                      tokens: t,
                      repaint: _paint,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            child: _aligned
                ? Row(
                    key: const ValueKey('aligned'),
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(LucideIcons.check, color: t.pri, size: 22),
                      const SizedBox(width: 6),
                      Text(
                        'أنت باتجاه القبلة',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          color: t.pri,
                        ),
                      ),
                    ],
                  )
                : _hasSensor
                ? Text(
                    key: const ValueKey('turn'),
                    diff > 0
                        ? 'أدر الهاتف يميناً ${diff.abs().round()}°'
                        : 'أدر الهاتف يساراً ${diff.abs().round()}°',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: t.ink,
                    ),
                  )
                : Text(
                    key: const ValueKey('no-sensor'),
                    'حساس البوصلة غير متاح — اتجاه القبلة الثابت بالأعلى',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15, color: t.muted),
                  ),
          ),
          if (lowAccuracy) ...[
            const SizedBox(height: 14),
            Text(
              'دقة البوصلة منخفضة — حرّك الهاتف على شكل 8 للمعايرة',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: t.goldText),
            ),
          ],
        ],
      ),
    );
  }
}

class _QiblaDialPainter extends CustomPainter {
  _QiblaDialPainter({
    required this.heading,
    required this.qiblaBearing,
    required this.aligned,
    required this.hasSensor,
    required this.tokens,
    required this.repaint,
  }) : super(repaint: repaint);

  final double heading;
  final double qiblaBearing;
  final bool aligned;
  final bool hasSensor;
  final KhatwaTokens tokens;
  final ValueNotifier<int> repaint;

  static const List<(double, String)> _cardinals = <(double, String)>[
    (0, 'ش'),
    (90, 'ق'),
    (180, 'ج'),
    (270, 'غ'),
  ];

  static double _screenAngle(double worldBearing, double heading) =>
      (worldBearing - heading - 90) * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2 - 8;
    final outer = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..color = tokens.pri.withValues(alpha: 0.55);
    // The dial's face: the app's raised surface, never a second palette.
    canvas
      ..drawCircle(centre, radius, outer)
      ..drawCircle(centre, radius - 4, Paint()..color = tokens.card)
      ..drawCircle(
        centre,
        radius - 4,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = tokens.line,
      );

    // Ticks: 5° fine, 30° stronger, 90° gold.
    for (var degree = 0; degree < 360; degree += 5) {
      final major = degree % 30 == 0;
      final cardinal = degree % 90 == 0;
      final angle = _screenAngle(degree.toDouble(), heading);
      final long = cardinal ? 18.0 : (major ? 12.0 : 6.0);
      final paint = Paint()
        ..strokeWidth = cardinal ? 2.2 : (major ? 1.5 : 0.8)
        ..strokeCap = StrokeCap.round
        ..color = cardinal ? tokens.gold : (major ? tokens.muted : tokens.line);
      final inner =
          centre +
          Offset(
            math.cos(angle) * (radius - 12 - long),
            math.sin(angle) * (radius - 12 - long),
          );
      final outerPoint =
          centre +
          Offset(
            math.cos(angle) * (radius - 12),
            math.sin(angle) * (radius - 12),
          );
      canvas.drawLine(inner, outerPoint, paint);
    }

    // Cardinal letters: positioned by heading, but painted upright.
    for (final (bearing, label) in _cardinals) {
      final angle = _screenAngle(bearing, heading);
      final pos =
          centre +
          Offset(
            math.cos(angle) * (radius - 44),
            math.sin(angle) * (radius - 44),
          );
      final painter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 19,
            fontWeight: FontWeight.w800,
            color: bearing == 0 ? tokens.goldText : tokens.ink,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      painter.paint(
        canvas,
        pos - Offset(painter.width / 2, painter.height / 2),
      );
    }

    // The needle: a strong two-tone pointer from the centre to the qibla.
    final qiblaAngle = _screenAngle(qiblaBearing, heading);
    final tip =
        centre +
        Offset(
          math.cos(qiblaAngle) * (radius - 54),
          math.sin(qiblaAngle) * (radius - 54),
        );
    final needle = Paint()
      ..strokeWidth = aligned ? 7 : 6
      ..strokeCap = StrokeCap.round
      ..color = aligned ? tokens.gold : tokens.pri;
    canvas.drawLine(centre, tip, needle);
    // A gold arrowhead at the Kaaba end, functional rather than ornamental.
    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(
        tip.dx - math.cos(qiblaAngle - 0.34) * 16,
        tip.dy - math.sin(qiblaAngle - 0.34) * 16,
      )
      ..lineTo(
        tip.dx - math.cos(qiblaAngle + 0.34) * 16,
        tip.dy - math.sin(qiblaAngle + 0.34) * 16,
      )
      ..close();
    canvas.drawPath(head, Paint()..color = aligned ? tokens.gold : tokens.pri);

    // Kaaba marker on the rim, exactly at the qibla bearing.
    final marker =
        centre +
        Offset(
          math.cos(qiblaAngle) * (radius - 18),
          math.sin(qiblaAngle) * (radius - 18),
        );
    canvas
      ..drawCircle(marker, aligned ? 11 : 9, Paint()..color = tokens.gold)
      ..drawCircle(marker, 4, Paint()..color = tokens.card);

    // Centre hub and a subtle fixed forward mark at the phone's top.
    final top = centre + Offset(0, -(radius - 24));
    canvas
      ..drawCircle(centre, 10, Paint()..color = tokens.pri)
      ..drawCircle(centre, 4, Paint()..color = tokens.card)
      ..drawCircle(top, 2.2, Paint()..color = tokens.muted);

    if (aligned) {
      canvas.drawCircle(
        centre,
        radius - 1,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = tokens.gold.withValues(alpha: 0.85),
      );
    }
    if (!hasSensor) {
      // A fixed bearing line when no sensor exists: honest, not animated.
      final a = _screenAngle(qiblaBearing, 0);
      final end =
          centre +
          Offset(math.cos(a) * (radius - 54), math.sin(a) * (radius - 54));
      canvas.drawLine(
        centre,
        end,
        Paint()
          ..strokeWidth = 2
          ..color = tokens.muted.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(_QiblaDialPainter old) =>
      old.heading != heading ||
      old.qiblaBearing != qiblaBearing ||
      old.aligned != aligned ||
      old.hasSensor != hasSensor ||
      old.tokens != tokens;
}
