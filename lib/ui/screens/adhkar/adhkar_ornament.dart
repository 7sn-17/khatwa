import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The gold ornament the design uses to separate a headline from the words
/// under it: a hairline that fades out at both ends with a small diamond in the
/// middle.
///
/// It is one widget because it appears twice — under the hero's tagline and
/// under the reminder strip's sentence — and the two must not drift apart. It
/// is decorative and never hit-tested.
class AdhkarOrnamentDivider extends StatelessWidget {
  /// Creates the ornament.
  const AdhkarOrnamentDivider({
    required this.color,
    required this.lineAlpha,
    required this.diamondSize,
    this.width = 110,
    super.key,
  });

  /// The gold the ornament is drawn in.
  final Color color;

  /// The alpha of the two hairlines (the diamond is drawn at full strength).
  final double lineAlpha;

  /// The side of the rotated square in the middle.
  final double diamondSize;

  /// The ornament's total width.
  final double width;

  @override
  Widget build(BuildContext context) {
    // Physical alignments on purpose: the ornament is symmetric, so it must
    // read the same whichever way the surrounding text runs.
    Widget line({required bool brightAtLeft}) => Expanded(
      child: Container(
        height: 1,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: brightAtLeft ? Alignment.centerLeft : Alignment.centerRight,
            end: brightAtLeft ? Alignment.centerRight : Alignment.centerLeft,
            colors: <Color>[
              color.withValues(alpha: lineAlpha),
              color.withValues(alpha: 0),
            ],
          ),
        ),
      ),
    );
    return SizedBox(
      width: width,
      child: Row(
        children: <Widget>[
          // In an RTL row this first child is the physical right segment: it is
          // bright next to the diamond and fades outward.
          line(brightAtLeft: true),
          const SizedBox(width: 6),
          Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: diamondSize,
              height: diamondSize,
              color: color,
            ),
          ),
          const SizedBox(width: 6),
          line(brightAtLeft: false),
        ],
      ),
    );
  }
}
