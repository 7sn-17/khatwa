import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Pre-composite a translucent foreground colour over the card
/// gradient's colour at that spot, returning a SOLID colour.
///
/// RULE: any foreground element the arc band passes behind MUST use
/// this (not a translucent `withOpacity` fill). A translucent fill
/// lets the arc show through and changes the element's colour where
/// the band crosses it; a solid pre-composited colour is exactly
/// what the element looked like over the plain gradient, and the
/// arc behind it can no longer affect it. `Color.alphaBlend` does
/// the exact src-over compositing, so the result is pixel-identical
/// to the translucent version over the plain gradient.
Color solidOver(Color foreground, Color background) =>
    Color.alphaBlend(foreground, background);

/// The HTML hero `::after` decorative ring, drawn as an arc only.
///
/// HTML draws a full bordered circle offset outside the card's top/left
/// corner and hides the rest with `overflow:hidden`. That full-circle +
/// clipping trick leaked outside the card in dark mode, so Flutter must
/// NOT reproduce it: this widget draws ONLY the arc segment that lies
/// inside the card, with `CustomPainter.drawArc`. No circle is ever
/// drawn and no clip is needed to hide one — the sweep is bounded by
/// the crossings of the stroke's OUTER edge with the card's top and
/// left edges, so every painted pixel lies inside the card rect.
///
/// Drop-in replacement for the old `Positioned` bordered-circle
/// `Container`. Geometry is given in CARD coordinates, exactly as the
/// HTML `::after` states it:
/// * [diameter] — the HTML circle diameter;
/// * [top] — the HTML `top` offset (negative: the circle hangs above
///   the card's top edge);
/// * [left] — the HTML `inset-inline-end` offset (negative; RTL:
///   inline-end IS the left edge, so the circle hangs beyond the
///   card's left edge);
/// * [strokeWidth] — the HTML border width, [opacity] its alpha.
///
/// The visible arc enters through the top edge and exits through the
/// left edge. [padTop] / [padLeft] tell the widget how far the
/// enclosing [Stack]'s origin sits inside the card (the card
/// container's padding — 0 when the [Stack] fills the card); they only
/// shift where the paint box is placed, never the arc itself.
///
/// Callers must pick a [diameter] whose bottom (`top + diameter`) and
/// right (`left + diameter`) stay inside the card — a short card needs
/// a smaller circle (the group ranking first-place row uses 130px,
/// because the HTML 140px would spill below its bottom edge).
class HeroArc extends StatelessWidget {
  const HeroArc({
    super.key,
    required this.diameter,
    required this.top,
    required this.left,
    required this.strokeWidth,
    this.opacity = 0.06,
    this.padTop = 0,
    this.padLeft = 0,
  });

  /// HTML circle diameter, e.g. 150 for the Today / group-wird /
  /// Mushaf heroes, 140 for Statistics.
  final double diameter;

  /// HTML `top` offset in card coordinates (negative).
  final double top;

  /// HTML `inset-inline-end` offset in card coordinates (negative).
  final double left;

  /// HTML border width.
  final double strokeWidth;

  /// HTML border alpha (white).
  final double opacity;

  /// Card container's top padding: the enclosing Stack's origin sits
  /// this far inside the card.
  final double padTop;

  /// Card container's left padding.
  final double padLeft;

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top - padTop,
      left: left - padLeft,
      child: IgnorePointer(
        child: CustomPaint(
          size: Size(diameter, diameter),
          painter: _HeroArcPainter(
            diameter: diameter,
            top: top,
            left: left,
            strokeWidth: strokeWidth,
            opacity: opacity,
          ),
        ),
      ),
    );
  }
}

class _HeroArcPainter extends CustomPainter {
  _HeroArcPainter({
    required this.diameter,
    required this.top,
    required this.left,
    required this.strokeWidth,
    required this.opacity,
  });

  final double diameter;
  final double top;
  final double left;
  final double strokeWidth;
  final double opacity;

  /// How far the arc extends past each card edge (30°): the band's
  /// ends sit outside the card and the card's clip cuts them, so
  /// the arc reads as connected to both edges instead of cut off.
  /// See the comment in [paint].
  static const double _edgeExtension = 0.5236; // 30° in radians

  @override
  void paint(Canvas canvas, Size size) {
    final outerRadius = diameter / 2;
    // Centre of the HTML circle, in the paint box's coordinates.
    final cx = outerRadius;
    final cy = outerRadius;
    // The stroke is centred on this radius.
    final radius = outerRadius - strokeWidth / 2;
    // Distance from the centre to the card's top / left edges: the
    // card's top edge sits -top px below the paint box's top edge
    // (top is negative), likewise left.
    final cyCard = outerRadius + top;
    final cxCard = outerRadius + left;
    // Angles for drawArc: 0 = +x, positive = clockwise (y points
    // down). The arc enters through the top edge and exits through
    // the left edge. To keep the WHOLE stroke inside the card, bound
    // the sweep by the crossings of the stroke's OUTER edge with
    // those edges:
    //   top edge:    sin(start) = -cyCard / outerRadius
    //   left edge:   cos(end)   = -cxCard / outerRadius
    //
    // Then EXTEND the sweep 30° past both crossings. The bounded
    // sweep alone ends in a flat cut that only touches each edge at
    // a single point, so the arc looks cut off / not connected to
    // the edges. Extending it puts the band's ends OUTSIDE the card,
    // and the card container (Clip.antiAlias, like HTML
    // overflow:hidden) cuts the band at the edges — so the arc
    // STARTS from the top edge and ENDS at the left edge with its
    // full band width crossing each edge, exactly like the HTML.
    // Inside the card the visible arc is unchanged except that it
    // now reaches both edges; nothing can leak outside because the
    // card clips it.
    final startAngle =
        -math.asin((cyCard / outerRadius).clamp(-1.0, 1.0)) - _edgeExtension;
    final endAngle =
        math.pi / 2 +
        math.asin((cxCard / outerRadius).clamp(-1.0, 1.0)) +
        _edgeExtension;
    if (endAngle <= startAngle) return;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;
    canvas.drawArc(
      Rect.fromCircle(center: Offset(cx, cy), radius: radius),
      startAngle,
      endAngle - startAngle,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _HeroArcPainter oldDelegate) =>
      diameter != oldDelegate.diameter ||
      top != oldDelegate.top ||
      left != oldDelegate.left ||
      strokeWidth != oldDelegate.strokeWidth ||
      opacity != oldDelegate.opacity;
}
