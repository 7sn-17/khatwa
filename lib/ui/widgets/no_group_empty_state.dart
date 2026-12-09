import 'dart:math' as math;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/hero_arc.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// New-user empty state (user in no group yet) — the hero card only.
///
/// From the HTML prototype (`#todayCard` empty): a gradient card
/// with the dashed-ring art, title, detail and three actions
/// (create group / join by code / discover public groups).
///
/// The steps card was deleted on purpose: it only repeated what
/// the hero card above already says. The caller (Today screen)
/// centres this card vertically in the middle of the screen; the
/// top bar and bottom nav stay visible, exactly like the HTML
/// shell.
///
/// The general ranking stays visible to a user with no group — that
/// is the Ranking tab itself, not part of this widget.
///
/// All three actions are real callbacks; the caller (Today screen)
/// opens create-group, the join-by-code sheet, or the Groups tab.
/// Flat: no shadow anywhere on the card or the buttons — the HTML
/// has none.
class NoGroupEmptyState extends StatelessWidget {
  const NoGroupEmptyState({
    super.key,
    required this.onCreate,
    required this.onJoin,
    required this.onDiscover,
  });

  final VoidCallback onCreate;
  final VoidCallback onJoin;
  final VoidCallback onDiscover;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment(-0.34, -1),
          end: Alignment(0.34, 1),
          colors: <Color>[KhatwaColors.hero, KhatwaColors.heroDeep],
        ),
        borderRadius: BorderRadius.all(Radius.circular(24)),
      ),
      padding: const EdgeInsets.fromLTRB(24, 36, 24, 28),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          // Decorative corner arc, drawn as an ARC ONLY (see
          // _CornerArcPainter): no full circle is ever created, so
          // nothing can render outside the card — the earlier
          // full-circle + clipping version leaked outside the card
          // in dark mode.
          //
          // HTML `.today-card::after` is a 150px circle hung off
          // the card's top corner (top:-40, border 26, white 6%),
          // but the user wants this arc BIG and clearly connected
          // to the card's edges: a 190px-radius arc centred on the
          // card's TOP-RIGHT corner, entering through the top edge
          // and exiting through the right (length) edge, its band
          // straddling both edges so it reads as connected to
          // them, not floating or cut off. Slightly stronger
          // (white 10%) than the HTML's 6% so it is clearly
          // visible in both light and dark mode.
          const _TopRightArc(),
          Column(
            // Size to the content, not to the Stack's full height,
            // or the card stretches tall with empty green space
            // below the buttons.
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SizedBox(
                width: 104,
                height: 104,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    CustomPaint(
                      size: const Size(104, 104),
                      painter: _DashedCirclePainter(
                        // SOLID (pre-composited over the gradient at
                        // this spot): the decorative arc band passes
                        // behind this art, so a translucent gold dash
                        // would let the arc show through and change
                        // its colour where the band crosses it.
                        color: solidOver(
                          const Color(0xA6E7C26E),
                          Color.lerp(
                            KhatwaColors.hero,
                            KhatwaColors.heroDeep,
                            0.25,
                          )!,
                        ),
                      ),
                    ),
                    Container(
                      width: 78,
                      height: 78,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        // SOLID (pre-composited over the gradient at
                        // this spot): the arc band passes behind this
                        // circle, so a translucent white fill/border
                        // would let the arc show through and wash
                        // the circle out where the band crosses it.
                        color: solidOver(
                          Colors.white.withValues(alpha: 0.14),
                          Color.lerp(
                            KhatwaColors.hero,
                            KhatwaColors.heroDeep,
                            0.25,
                          )!,
                        ),
                        border: Border.all(
                          color: solidOver(
                            Colors.white.withValues(alpha: 0.22),
                            Color.lerp(
                              KhatwaColors.hero,
                              KhatwaColors.heroDeep,
                              0.25,
                            )!,
                          ),
                        ),
                      ),
                      child: const Icon(
                        LucideIcons.users,
                        size: 38,
                        color: Colors.white,
                      ),
                    ),
                    Positioned(
                      bottom: 2,
                      left: 2,
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: KhatwaColors.gold,
                          border: Border.all(
                            color: KhatwaColors.heroDeep,
                            width: 3,
                          ),
                        ),
                        child: const Icon(
                          LucideIcons.plus,
                          size: 17,
                          color: Color(0xFF3D2C05),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Text(
                l10n.noGroupTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                  fontFamily: AppTheme.fontFamily,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 12),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 300),
                child: Text(
                  l10n.noGroupEmptyDetail,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Color(0xFFCFE8DD),
                    fontSize: 14,
                    height: 1.85,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
              const SizedBox(height: 24),
              KhatwaPressScale(
                child: KhatwaGoldButton(
                  label: l10n.createGroup,
                  icon: LucideIcons.users,
                  onPressed: onCreate,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _HeroSoftButton(
                      label: l10n.joinByCode,
                      icon: LucideIcons.keyRound,
                      onPressed: onJoin,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _HeroSoftButton(
                      label: l10n.discoverGroups,
                      icon: LucideIcons.globe,
                      onPressed: onDiscover,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Soft translucent button on the dark gradient card (HTML
/// `.btn.hero-soft`): white 14% fill, white text, no shadow.
class _HeroSoftButton extends StatelessWidget {
  const _HeroSoftButton({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      child: SizedBox(
        height: 42,
        child: Material(
          color: Colors.white.withValues(alpha: 0.14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Icon(icon, size: 17, color: Colors.white),
                  const SizedBox(width: 5),
                  Flexible(
                    child: Text(
                      label,
                      // HTML wraps the label onto two lines when
                      // needed; never ellipsize it.
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Large corner arc for the empty-state hero card, drawn as an
/// ARC ONLY.
///
/// The arc is centred on the card's top-right corner and spans
/// exactly the quarter from the right edge (angle 90°) to the top
/// edge (angle 180°): it enters through the top edge and exits
/// through the right edge, and the 26px band straddles both edges
/// so it reads as connected to them. Only this quarter is ever
/// painted — no full circle exists anywhere in the tree, so nothing
/// can leak outside the card in dark mode; the card container's
/// own clip only trims the half of the band that sits on the edges.
class _TopRightArc extends StatelessWidget {
  const _TopRightArc();

  @override
  Widget build(BuildContext context) {
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // The Stack sits inside the card's padding (24 left,
          // 36 top), so the card's top-right corner in Stack
          // coordinates is (width + 24, -36).
          return CustomPaint(
            painter: _CornerArcPainter(
              corner: Offset(constraints.maxWidth + 24, -36),
              radius: 190,
            ),
          );
        },
      ),
    );
  }
}

class _CornerArcPainter extends CustomPainter {
  _CornerArcPainter({required this.corner, required this.radius});

  /// The card's top-right corner, in paint coordinates.
  final Offset corner;

  /// Arc radius to the middle of the band.
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 26;
    // Extended 30° past both edges: the band's ends sit OUTSIDE the
    // card and the card's own clip (Clip.antiAlias, like HTML
    // overflow:hidden) cuts them, so the arc STARTS from the top
    // edge and ENDS at the right edge with its full band width
    // crossing each edge — connected, not cut off. Without the
    // extension the band would end in a flat cut that only touches
    // each edge at a single point.
    canvas.drawArc(
      Rect.fromCircle(center: corner, radius: radius - 13),
      math.pi / 2 - math.pi / 6,
      math.pi / 2 + math.pi / 3,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_CornerArcPainter oldDelegate) =>
      oldDelegate.corner != corner || oldDelegate.radius != radius;
}

/// Dashed ring for the empty-state art (HTML `.ea-ring`).
class _DashedCirclePainter extends CustomPainter {
  _DashedCirclePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    const double dash = 7;
    const double gap = 5;
    final radius = size.width / 2 - 2;
    final circumference = 2 * math.pi * radius;
    double drawn = 0;
    while (drawn < circumference) {
      final start = drawn / radius;
      final double end = math.min(
        (drawn + dash) / radius,
        circumference / radius,
      );
      canvas.drawArc(
        Rect.fromCircle(
          center: Offset(size.width / 2, size.height / 2),
          radius: radius,
        ),
        start - math.pi / 2,
        end - start,
        false,
        paint,
      );
      drawn += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashedCirclePainter oldDelegate) =>
      oldDelegate.color != color;
}
