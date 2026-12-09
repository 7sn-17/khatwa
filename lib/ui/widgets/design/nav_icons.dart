// ignore_for_file: lines_longer_than_80_chars, require_trailing_commas, prefer_const_constructors, sort_child_properties_last, prefer_const_literals_to_create_immutables
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The four bottom-bar glyphs, transcribed from the prototype's inline SVG.
///
/// The design's rule is Instagram's: **one shape per tab**. The same path is
/// stroked when idle and filled when selected — nothing is swapped, resized or
/// recoloured to a different icon, and the outlined/filled pair keeps the same
/// geometry (the fills are cut where the stroke has a hole, e.g. the door of
/// the house and the spine of the mushaf).
enum NavGlyph {
  /// اليوم — an arched house.
  today,

  /// المصحف — an open mushaf on its rehal.
  mushaf,

  /// المجموعات — two people.
  groups,

  /// الترتيب — a trophy.
  rank,
}

/// Draws one [NavGlyph] in the design's 24×24 grid.
class NavIcon extends StatelessWidget {
  /// Creates a nav glyph.
  const NavIcon({
    required this.glyph,
    required this.active,
    required this.color,
    this.size = 24,
    super.key,
  });

  /// Which tab.
  final NavGlyph glyph;

  /// Whether the tab is selected (fills the shape).
  final bool active;

  /// The ink colour.
  final Color color;

  /// Logical size in the 24 grid.
  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _NavPainter(glyph: glyph, color: color, filled: false),
            ),
          ),
          Positioned.fill(
            child: AnimatedOpacity(
              opacity: active ? 1 : 0,
              duration: KhatwaMotion.control,
              curve: Curves.easeOut,
              child: CustomPaint(
                painter: _NavPainter(glyph: glyph, color: color, filled: true),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavPainter extends CustomPainter {
  _NavPainter({required this.glyph, required this.color, required this.filled});

  final NavGlyph glyph;
  final Color color;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / 24;
    canvas.save();
    canvas.scale(scale);

    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    switch (glyph) {
      case NavGlyph.today:
        _today(canvas, stroke, fill);
        break;
      case NavGlyph.mushaf:
        _mushaf(canvas, stroke, fill);
        break;
      case NavGlyph.groups:
        _groups(canvas, stroke, fill);
        break;
      case NavGlyph.rank:
        _rank(canvas, stroke, fill);
        break;
    }
    canvas.restore();
  }

  void _today(Canvas canvas, Paint stroke, Paint fill) {
    final roof = Path()
      ..moveTo(4.2, 11.4)
      ..lineTo(12, 4.6)
      ..lineTo(19.8, 11.4);
    final body = Path()
      ..moveTo(6, 9.9)
      ..lineTo(6, 19.2)
      ..quadraticBezierTo(6, 20.8, 7.6, 20.8)
      ..lineTo(16.4, 20.8)
      ..quadraticBezierTo(18, 20.8, 18, 19.2)
      ..lineTo(18, 9.9);
    final door = Path()
      ..moveTo(9.6, 20.8)
      ..lineTo(9.6, 16.9)
      ..quadraticBezierTo(9.6, 14.5, 12, 14.5)
      ..quadraticBezierTo(14.4, 14.5, 14.4, 16.9)
      ..lineTo(14.4, 20.8);

    if (!filled) {
      canvas
        ..drawPath(roof, stroke)
        ..drawPath(body, stroke)
        ..drawPath(door, stroke);
      return;
    }
    final silhouette = Path()
      ..moveTo(4.2, 11.4)
      ..lineTo(12, 4.6)
      ..lineTo(19.8, 11.4)
      ..lineTo(19.8, 19.2)
      ..quadraticBezierTo(19.8, 20.8, 18, 20.8)
      ..lineTo(7.6, 20.8)
      ..quadraticBezierTo(6, 20.8, 6, 19.2)
      ..close();
    final cut = Path()
      ..moveTo(9.6, 20.9)
      ..lineTo(9.6, 16.9)
      ..quadraticBezierTo(9.6, 14.5, 12, 14.5)
      ..quadraticBezierTo(14.4, 14.5, 14.4, 16.9)
      ..lineTo(14.4, 20.9)
      ..close();
    canvas.drawPath(
      Path.combine(PathOperation.difference, silhouette, cut),
      fill,
    );
  }

  void _mushaf(Canvas canvas, Paint stroke, Paint fill) {
    final book = Path()
      ..moveTo(12, 5.9)
      ..cubicTo(10.2, 4.4, 7.6, 3.8, 4.2, 4.1)
      ..lineTo(4.2, 15.5)
      ..cubicTo(7.6, 15.2, 10.2, 15.8, 12, 17.3)
      ..cubicTo(13.8, 15.8, 16.4, 15.2, 19.8, 15.5)
      ..lineTo(19.8, 4.1)
      ..cubicTo(16.4, 3.8, 13.8, 4.4, 12, 5.9)
      ..close();
    final spine = Path()
      ..moveTo(12, 5.9)
      ..lineTo(12, 17.3);
    final legs = Path()
      ..moveTo(7.4, 18.1)
      ..lineTo(16.6, 21.8)
      ..moveTo(16.6, 18.1)
      ..lineTo(7.4, 21.8);

    if (!filled) {
      canvas
        ..drawPath(book, stroke)
        ..drawPath(spine, stroke)
        ..drawPath(legs, stroke);
      return;
    }
    final cut = Path()..addRect(Rect.fromLTRB(11.1, 4, 12.9, 18));
    canvas
      ..drawPath(Path.combine(PathOperation.difference, book, cut), fill)
      ..drawPath(legs, stroke);
  }

  void _groups(Canvas canvas, Paint stroke, Paint fill) {
    final body = Path()
      ..moveTo(16, 21)
      ..lineTo(16, 19)
      ..arcToPoint(const Offset(12, 15), radius: const Radius.circular(4))
      ..lineTo(6, 15)
      ..arcToPoint(const Offset(2, 19), radius: const Radius.circular(4))
      ..lineTo(2, 21);
    final shoulder = Path()
      ..moveTo(22, 21)
      ..lineTo(22, 19)
      ..arcToPoint(const Offset(19, 15.13), radius: const Radius.circular(4));
    final second = Path()
      ..moveTo(16, 3.13)
      ..arcToPoint(
        const Offset(16, 10.88),
        radius: const Radius.circular(4),
        clockwise: true,
      );

    if (!filled) {
      canvas
        ..drawCircle(const Offset(9, 7), 4, stroke)
        ..drawPath(body, stroke)
        ..drawPath(shoulder, stroke)
        ..drawPath(second, stroke);
      return;
    }
    canvas
      ..drawCircle(const Offset(9, 7), 4, fill)
      ..drawPath(
        Path()
          ..moveTo(16.6, 21)
          ..lineTo(16.6, 19)
          ..arcToPoint(const Offset(13, 15.4), radius: const Radius.circular(4))
          ..lineTo(5, 15.4)
          ..arcToPoint(const Offset(1.4, 19), radius: const Radius.circular(4))
          ..lineTo(1.4, 21)
          ..close(),
        fill,
      )
      ..drawCircle(const Offset(17, 7.2), 3.6, fill);
  }

  void _rank(Canvas canvas, Paint stroke, Paint fill) {
    final cup = Path()
      ..moveTo(18, 2.6)
      ..lineTo(6, 2.6)
      ..lineTo(6, 9)
      ..arcToPoint(const Offset(18, 9), radius: const Radius.circular(6))
      ..close();
    final leftHandle = Path()
      ..moveTo(6, 9)
      ..lineTo(4.5, 9)
      ..arcToPoint(const Offset(4.5, 4), radius: const Radius.circular(2.5))
      ..lineTo(6, 4);
    final rightHandle = Path()
      ..moveTo(18, 9)
      ..lineTo(19.5, 9)
      ..arcToPoint(const Offset(19.5, 4), radius: const Radius.circular(2.5))
      ..lineTo(18, 4);
    final stem = Path()
      ..moveTo(10, 14.66)
      ..lineTo(10, 17)
      ..quadraticBezierTo(10, 17.83, 9.03, 18.21)
      ..quadraticBezierTo(7, 19.24, 7, 22);
    final stem2 = Path()
      ..moveTo(14, 14.66)
      ..lineTo(14, 17)
      ..quadraticBezierTo(14, 17.83, 14.97, 18.21)
      ..quadraticBezierTo(17, 19.24, 17, 22);
    final base = Path()
      ..moveTo(4, 22)
      ..lineTo(20, 22);

    if (!filled) {
      canvas
        ..drawPath(leftHandle, stroke)
        ..drawPath(rightHandle, stroke)
        ..drawPath(base, stroke)
        ..drawPath(stem, stroke)
        ..drawPath(stem2, stroke)
        ..drawPath(cup, stroke);
      return;
    }
    canvas
      ..drawPath(cup, fill)
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(10.4, 13.6, 3.2, 5.2),
          const Radius.circular(1),
        ),
        fill,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(7, 19.6, 10, 2.6),
          const Radius.circular(1.3),
        ),
        fill,
      );
  }

  @override
  bool shouldRepaint(_NavPainter old) =>
      old.filled != filled || old.color != color || old.glyph != glyph;
}
