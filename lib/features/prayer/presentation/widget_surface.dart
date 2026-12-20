import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:khatwa/features/prayer/data/widget_snapshot.dart';
import 'package:material_ui/material_ui.dart';

/// The real material surfaces behind the prayer widgets.
///
/// Both this painter (gallery previews) and the native widget renderer
/// (`KhatwaWidgets.kt`) draw the same layers: a scaled gradient, soft radial
/// light blobs, highlight sweeps, inner shadows and hairline edges. Nothing
/// here is animated; the preview and the home-screen bitmap are painted once
/// per size and cached.
abstract final class PrayerWidgetSurface {
  const PrayerWidgetSurface._();

  /// Paints [background] into [size] with the widget's corner [radius].
  /// Transparent paints nothing (the wallpaper is the background).
  static void paint(
    Canvas canvas,
    Size size,
    PrayerWidgetBackground background, {
    required double radius,
  }) {
    if (background == PrayerWidgetBackground.transparent) return;
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;
    final u = math.min(w, h);
    final rect = Offset.zero & size;
    final r = radius.clamp(0.0, u / 2);
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(r));

    canvas
      ..save()
      ..clipRRect(rr);

    var edgeTop = 0;
    var edgeMid = 0;
    var edgeBottom = 0;
    var highlight = 0;

    switch (background) {
      case PrayerWidgetBackground.transparent:
        break;
      case PrayerWidgetBackground.glass:
        // Frosted translucent glass: a bright top fading into a cool mint
        // body with a deeper green foot, plus soft internal light blooms.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0x8CFFFFFF), Color(0x4DF0FAF6), Color(0x33122922)],
          const [0, 0.34, 1],
        );
        _blob(canvas, Offset(w * 0.18, h * 0.10), u * 0.86, const [
          Color(0x59FFFFFF),
          Color(0x00FFFFFF),
        ]);
        _blob(canvas, Offset(w * 0.86, h * 0.90), u * 0.78, const [
          Color(0x4037B79A),
          Color(0x0037B79A),
        ]);
        _blob(canvas, Offset(w * 0.50, h * 0.42), u * 0.95, const [
          Color(0x1FFFFFFF),
          Color(0x00FFFFFF),
        ]);
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(w * 0.72, h),
          const [Color(0x4DFFFFFF), Color(0x0DFFFFFF), Color(0x14FFFFFF)],
          const [0, 0.48, 1],
        );
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.36), const [
          Color(0x38FFFFFF),
          Color(0x00FFFFFF),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.52), Offset(0, h), const [
          Color(0x00000000),
          Color(0x52071F19),
        ]);
        edgeTop = 0xB3FFFFFF;
        edgeMid = 0x59FFFFFF;
        edgeBottom = 0x3D061C16;
        highlight = 0xCCFFFFFF;
      case PrayerWidgetBackground.mist:
        // Pale frosted mist: lighter and softer than glass, for light
        // wallpapers. Slightly translucent, milky mint-white with airy blooms.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0xF2FBF9F5), Color(0xE8F5FAF7), Color(0xDDEBF3EE)],
          const [0, 0.45, 1],
        );
        _blob(canvas, Offset(w * 0.20, h * 0.20), u * 0.95, const [
          Color(0x66D3ECE1),
          Color(0x00D3ECE1),
        ]);
        _blob(canvas, Offset(w * 0.86, h * 0.78), u * 0.85, const [
          Color(0x55D9E9F3),
          Color(0x00D9E9F3),
        ]);
        _blob(canvas, Offset(w * 0.55, h * 0.05), u * 0.85, const [
          Color(0x99FFFFFF),
          Color(0x00FFFFFF),
        ]);
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(w * 0.72, h),
          const [Color(0x33FFFFFF), Color(0x00FFFFFF), Color(0x1AFFFFFF)],
          const [0, 0.5, 1],
        );
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.34), const [
          Color(0x40FFFFFF),
          Color(0x00FFFFFF),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.55), Offset(0, h), const [
          Color(0x00000000),
          Color(0x242B4C42),
        ]);
        edgeTop = 0xE6FFFFFF;
        edgeMid = 0xA6FFFFFF;
        edgeBottom = 0x7A4D665D;
        highlight = 0xE6FFFFFF;
      case PrayerWidgetBackground.dark:
        // Khatwa's exact dark card (#142520), lifted at the top by card2
        // (#1B332B) and grounded by a soft emerald glow and inner shadow.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0xFF192E28), Color(0xFF142520), Color(0xFF11201B)],
          const [0, 0.45, 1],
        );
        _blob(canvas, Offset(w * 0.82, h * 0.08), u * 0.95, const [
          Color(0x1F2FB59A),
          Color(0x002FB59A),
        ]);
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.42), const [
          Color(0x331B332B),
          Color(0x00142520),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.50), Offset(0, h), const [
          Color(0x00000000),
          Color(0x52091310),
        ]);
        edgeTop = 0x4D9BC7B8;
        edgeMid = 0x2E22372F;
        edgeBottom = 0x520B1513;
        highlight = 0x4DFFFFFF;
      case PrayerWidgetBackground.light:
        // Khatwa's exact light card (#FFFFFF) with a faint top lift, a soft
        // mint foot and the app's own line colour as a hairline.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFFF3F7F5)],
          const [0, 0.56, 1],
        );
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.30), const [
          Color(0xFFFFFFFF),
          Color(0x00F5FAF8),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.55), Offset(0, h), const [
          Color(0x00000000),
          Color(0x1FBDD3CB),
        ]);
        edgeTop = 0xFFEDF4F1;
        edgeMid = 0xFFE0E8E4;
        edgeBottom = 0xFFC9D9D2;
        highlight = 0xCCFFFFFF;
      case PrayerWidgetBackground.golden:
        // Warm satin gold with a soft light sheen; text defaults dark.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [
            Color(0xFFF9EDD1),
            Color(0xFFEFD395),
            Color(0xFFDDB566),
            Color(0xFFC4933F),
          ],
          const [0, 0.30, 0.68, 1],
        );
        _blob(canvas, Offset(w * 0.22, h * 0.10), u * 1.0, const [
          Color(0x99FFF9E8),
          Color(0x00FFF9E8),
        ]);
        _blob(canvas, Offset(w * 0.88, h * 0.90), u * 0.85, const [
          Color(0x55A86B1C),
          Color(0x00A86B1C),
        ]);
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(w, h),
          const [Color(0x4DFFFFFF), Color(0x00FFFFFF), Color(0x267A5214)],
          const [0, 0.42, 1],
        );
        _linear(canvas, rect, Offset(0, h * 0.48), Offset(0, h), const [
          Color(0x00000000),
          Color(0x594A2C08),
        ]);
        edgeTop = 0xCCFFF9E6;
        edgeMid = 0x80F4E2B2;
        edgeBottom = 0x805A3A0D;
        highlight = 0xCCFFFFFF;
      case PrayerWidgetBackground.liquid:
        // Flowing emerald → teal with organic light blooms, layered waves, a
        // touch of gold and a glossy sweep frozen into the render.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(w, h),
          const [
            Color(0xFF0D5A50),
            Color(0xFF0A3D38),
            Color(0xFF0B625B),
            Color(0xFF072D29),
          ],
          const [0, 0.35, 0.72, 1],
        );
        _blob(canvas, Offset(w * 0.78, h * 0.18), u * 0.85, const [
          Color(0x8C4FD2BE),
          Color(0x004FD2BE),
        ]);
        _blob(canvas, Offset(w * 0.12, h * 0.58), u * 0.80, const [
          Color(0x7A0FA488),
          Color(0x000FA488),
        ]);
        _blob(canvas, Offset(w * 0.86, h * 0.86), u * 0.70, const [
          Color(0x6625B9A7),
          Color(0x0025B9A7),
        ]);
        _blob(canvas, Offset(w * 0.22, h * 0.84), u * 0.55, const [
          Color(0x66E8C57A),
          Color(0x00E8C57A),
        ]);
        _waveFill(canvas, w, h, 0.60, 0.54, 0.08, const [
          Color(0x552CC2AC),
          Color(0x14072E29),
        ]);
        _waveFill(canvas, w, h, 0.72, 0.66, 0.06, const [
          Color(0x4D0B6B5D),
          Color(0x14051C19),
        ]);
        _waveFill(canvas, w, h, 0.84, 0.79, 0.045, const [
          Color(0x400C8373),
          Color(0x1A031512),
        ]);
        _waveCrest(
          canvas,
          w,
          h,
          0.72,
          0.66,
          0.06,
          0x55F0D089,
          math.max<double>(1, u * 0.006),
        );
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(w * 0.95, h * 0.62),
          const [Color(0x38FFFFFF), Color(0x00FFFFFF)],
          const [0, 0.58],
        );
        _linear(canvas, rect, Offset(0, h * 0.55), Offset(0, h), const [
          Color(0x00000000),
          Color(0x66031A16),
        ]);
        edgeTop = 0x66D6F5EC;
        edgeMid = 0x33FFFFFF;
        edgeBottom = 0x26031612;
        highlight = 0x80FFFFFF;
      case PrayerWidgetBackground.night:
        // Deep green-black vertical gradient with a calm emerald glow.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0xFF12332B), Color(0xFF0A1F1A), Color(0xFF040E0C)],
          const [0, 0.42, 1],
        );
        _blob(canvas, Offset(w * 0.76, h * 0.14), u * 0.90, const [
          Color(0x4D2CAE94),
          Color(0x002CAE94),
        ]);
        _blob(canvas, Offset(w * 0.12, h * 0.82), u * 0.55, const [
          Color(0x1F0E6B5C),
          Color(0x000E6B5C),
        ]);
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.35), const [
          Color(0x1F8FD6C4),
          Color(0x008FD6C4),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.50), Offset(0, h), const [
          Color(0x00000000),
          Color(0x66020806),
        ]);
        edgeTop = 0x4D8CC4B4;
        edgeMid = 0x262C4A41;
        edgeBottom = 0x33040B09;
        highlight = 0x66D6F1E9;
      case PrayerWidgetBackground.waves:
        // Calm layered emerald waves rising along the bottom of a deep
        // emerald night, with a faint gold crest.
        _linear(
          canvas,
          rect,
          const Offset(0, 0),
          Offset(0, h),
          const [Color(0xFF114A40), Color(0xFF0B352F), Color(0xFF07241F)],
          const [0, 0.5, 1],
        );
        _blob(canvas, Offset(w * 0.18, h * 0.16), u * 0.85, const [
          Color(0x332CB8A0),
          Color(0x002CB8A0),
        ]);
        _waveFill(canvas, w, h, 0.58, 0.50, 0.095, const [
          Color(0x3D2FB8A2),
          Color(0x141A5A4F),
        ]);
        _waveFill(canvas, w, h, 0.72, 0.64, 0.075, const [
          Color(0x4D12836F),
          Color(0x140B3B34),
        ]);
        _waveFill(canvas, w, h, 0.86, 0.78, 0.055, const [
          Color(0x520E6558),
          Color(0x1F051C18),
        ]);
        _waveCrest(
          canvas,
          w,
          h,
          0.58,
          0.50,
          0.095,
          0x66E9C780,
          math.max<double>(1, u * 0.0065),
        );
        _linear(canvas, rect, const Offset(0, 0), Offset(0, h * 0.32), const [
          Color(0x2EFFFFFF),
          Color(0x00FFFFFF),
        ]);
        _linear(canvas, rect, Offset(0, h * 0.55), Offset(0, h), const [
          Color(0x00000000),
          Color(0x59030F0D),
        ]);
        edgeTop = 0x59D9F3EA;
        edgeMid = 0x33FFFFFF;
        edgeBottom = 0x26031512;
        highlight = 0x73FFFFFF;
    }

    if (highlight != 0) {
      final lineY = math.max<double>(1, u * 0.010);
      final lineWidth = math.max<double>(1, u * 0.0065);
      final hi = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = lineWidth
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true
        ..shader = ui.Gradient.linear(
          Offset(w * 0.18, 0),
          Offset(w * 0.82, 0),
          [const Color(0x00FFFFFF), Color(highlight), const Color(0x00FFFFFF)],
          const [0, 0.5, 1],
        );
      canvas.drawLine(Offset(w * 0.18, lineY), Offset(w * 0.82, lineY), hi);
    }
    canvas.restore();

    final stroke = math.max<double>(1, u * 0.0075);
    final inset = stroke / 2;
    final borderR = math.max<double>(0, r - inset);
    final edgeRect = RRect.fromRectAndRadius(
      Rect.fromLTWH(inset, inset, w - stroke, h - stroke),
      Radius.circular(borderR),
    );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(0, h),
        [Color(edgeTop), Color(edgeMid), Color(edgeBottom)],
        const [0, 0.48, 1],
      );
    canvas.drawRRect(edgeRect, edge);
  }

  static void _linear(
    Canvas canvas,
    Rect rect,
    Offset from,
    Offset to,
    List<Color> colors, [
    List<double>? stops,
  ]) {
    final paint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(from, to, colors, stops);
    canvas.drawRect(rect, paint);
  }

  static void _blob(
    Canvas canvas,
    Offset center,
    double radius,
    List<Color> colors,
  ) {
    final paint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.radial(center, radius, colors);
    canvas.drawCircle(center, radius, paint);
  }

  static Path _wavePath(
    double w,
    double h,
    double yStart,
    double yEnd,
    double dip, {
    bool close = true,
  }) {
    final path = Path()
      ..moveTo(0, h * yStart)
      ..cubicTo(
        w * 0.28,
        h * (yStart - dip),
        w * 0.48,
        h * (yEnd + dip),
        w * 0.72,
        h * yEnd,
      )
      ..cubicTo(
        w * 0.86,
        h * (yEnd - dip * 0.6),
        w * 0.94,
        h * (yEnd + dip * 0.3),
        w,
        h * yEnd,
      );
    if (close) {
      path
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
    }
    return path;
  }

  static void _waveFill(
    Canvas canvas,
    double w,
    double h,
    double yStart,
    double yEnd,
    double dip,
    List<Color> colors,
  ) {
    final path = _wavePath(w, h, yStart, yEnd, dip);
    final paint = Paint()
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(Offset(0, h * 0.45), Offset(0, h), colors);
    canvas.drawPath(path, paint);
  }

  static void _waveCrest(
    Canvas canvas,
    double w,
    double h,
    double yStart,
    double yEnd,
    double dip,
    int argb,
    double width,
  ) {
    final path = _wavePath(w, h, yStart, yEnd, dip, close: false);
    final color = Color(argb);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true
      ..shader = ui.Gradient.linear(
        const Offset(0, 0),
        Offset(w, 0),
        [color.withValues(alpha: 0), color, color.withValues(alpha: 0)],
        const [0, 0.5, 1],
      );
    canvas.drawPath(path, paint);
  }
}

/// A [CustomPainter] wrapper so previews and background swatches share the
/// exact surface renderer.
class PrayerWidgetSurfacePainter extends CustomPainter {
  const PrayerWidgetSurfacePainter({
    required this.background,
    required this.radius,
  });

  final PrayerWidgetBackground background;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) =>
      PrayerWidgetSurface.paint(canvas, size, background, radius: radius);

  @override
  bool shouldRepaint(covariant PrayerWidgetSurfacePainter oldDelegate) =>
      oldDelegate.background != background || oldDelegate.radius != radius;
}
