/// The Azkar Lab's shared visual vocabulary: the geometry every lab surface
/// agrees on, and the three scrims the owner asked for (side, top, bottom).
///
/// Every colour is a **Khatwa token** — `AdhkarStyle.overlay`, which is the
/// deep-green dark set — so the lab introduces no new palette, only new
/// composition (owner, 2026-12-17). Transparency, direction and intensity are
/// the only things tuned here.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_style.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Geometry and scrims shared by the lab's hero and its cards.
abstract final class LabStyle {
  const LabStyle._();

  /// The photo-overlay palette: the app's own deep greens (as tokens).
  static const KhatwaTokens overlay = AdhkarStyle.overlay;

  /// The hero's height as a fraction of the screen width — a wide landscape
  /// banner, never a square card. Clamped so a tablet does not get a wall and a
  /// small phone does not get a strip.
  static const double heroRatio = 0.62;
  static const double heroMin = 208;
  static const double heroMax = 300;

  /// A category card's height as a fraction of its own width: wider than tall.
  static const double cardRatio = 0.86;

  /// The gap between grid columns and rows — deliberately small, so the grid
  /// reads as one collection rather than floating tiles.
  static const double gridGap = 8;

  /// The outer inset the grid keeps. Small, but never zero: the safe area still
  /// keeps content off the system bars.
  static const double pageInset = 8;

  /// The floating capsule action bar.
  static const double barHeight = 34;
  static const double barRadius = barHeight / 2;
  static const double barInset = 7;
  static const double barButton = 26;
  static const double barIcon = 17;

  /// The category icon disc, top-right of a card.
  static const double discSize = 30;

  /// The hero text block's inset from the start edge (the physical right in
  /// RTL), and how much of the width it may use.
  static const double heroTextInset = 18;
  static const double heroTextWidthFactor = 0.72;

  /// The daily remembrance capsule's inset from the hero's bottom edge.
  static const double dhikrPillInset = 14;

  /// The icon that says "there is a list behind this", from the app's own
  /// Adhkar vocabulary.
  static const IconData listIcon = AdhkarIcons.count;

  /// The daily capsule's key, so a test can find it whatever the day picks.
  static const Key dhikrPillKey = ValueKey<String>('labDailyDhikr');

  /// The hero ornament divider's key, so a test can measure it against the
  /// supporting phrase it sits under.
  static const Key heroDividerKey = ValueKey<String>('labHeroDivider');

  /// The action bar's arrow: a **right-pointing** chevron, never mirrored, as
  /// the owner required.
  static const IconData forwardArrow = Lu.chevronRight;
}

/// The three scrims, each fading from an edge with no visible boundary.
///
/// * [side] — the strong wash on the physical **right** edge, where the Arabic
///   text lives, fading toward the centre so the artwork stays visible on the
///   left;
/// * [top] — a darkening from the upper edge for the icon and the title;
/// * [bottom] — a gentle darkening that supports the floating action bar
///   without becoming a footer.
class LabScrims extends StatelessWidget {
  /// Creates the scrims.
  const LabScrims({
    this.side = true,
    this.top = true,
    this.bottom = false,
    super.key,
  });

  /// The right-edge wash (the text side).
  final bool side;

  /// The upper-edge wash.
  final bool top;

  /// The lower-edge wash behind the action bar.
  final bool bottom;

  @override
  Widget build(BuildContext context) {
    const d = LabStyle.overlay;
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          if (side)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  // Physical right → left: the artwork does not mirror in RTL.
                  begin: Alignment.centerRight,
                  end: Alignment.centerLeft,
                  colors: <Color>[
                    d.bg.withValues(alpha: 0.92),
                    d.bg.withValues(alpha: 0.55),
                    d.bg.withValues(alpha: 0),
                  ],
                  stops: const <double>[0, 0.45, 1],
                ),
              ),
            ),
          if (top)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: <Color>[
                    d.bg.withValues(alpha: 0.55),
                    d.bg.withValues(alpha: 0),
                  ],
                  stops: const <double>[0, 0.55],
                ),
              ),
            ),
          if (bottom)
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: <Color>[
                    d.bg.withValues(alpha: 0.62),
                    d.bg.withValues(alpha: 0),
                  ],
                  stops: const <double>[0, 0.5],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
