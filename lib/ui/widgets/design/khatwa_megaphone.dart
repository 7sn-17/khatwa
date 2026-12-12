import 'package:hugeicons/hugeicons.dart';
import 'package:material_ui/material_ui.dart';

/// The approved glyph of «رأيك مسموع»: Hugeicons **Megaphone 02** in the
/// stroke-rounded style — the product owner's option 2.
///
/// Plain, like the notifications bell: no disc, no badge, no gold, no glow. The
/// caller passes the ink and the size, so the Today bar can draw it at 26 and
/// the send sheet at 22 without a second asset — and there is exactly one
/// megaphone in the app, so it can never drift from the approved shape.
class KhatwaMegaphone extends StatelessWidget {
  /// Draws the megaphone in [color].
  const KhatwaMegaphone({
    required this.color,
    super.key,
    this.size = 26,
    this.strokeWidth = 1.5,
  });

  /// The ink: the header's own text colour, exactly like the bell.
  final Color color;

  /// The glyph's box.
  final double size;

  /// The visual stroke weight.
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => HugeIcon(
    icon: HugeIcons.strokeRoundedMegaphone02,
    size: size,
    color: color,
    strokeWidth: strokeWidth,
  );
}
