/// One Azkar Lab category card: a wide, borderless landscape tile whose photo
/// fills it, whose words sit at the lower right, whose icon sits at the upper
/// right, and whose floating capsule action bar carries the real count and the
/// gold right-pointing button (owner, 2026-12-17).
library;

import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:material_ui/material_ui.dart';

/// A lab category tile.
class AdhkarLandingCard extends StatelessWidget {
  /// Creates the tile.
  const AdhkarLandingCard({
    required this.category,
    this.onTap,
    this.countLabel,
    super.key,
  });

  /// The category this tile stands for.
  final AdhkarCategoryView category;

  /// Opens the category. `null` leaves the tile inert.
  final VoidCallback? onTap;

  /// The count and its Arabic label, already localised. `null` draws the
  /// chevron alone rather than a number nobody can vouch for.
  final String? countLabel;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarLandingStyle.overlay;
    final label = countLabel;
    final live = onTap != null;

    final card = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          AdhkarImageSlotView(
            slot: category.slot,
            alignment: category.crop ?? _cropFor(category.id),
            cacheHeight: 480,
          ),
          const AdhkarLandingScrims(bottom: true),
          // The category icon: upper **right** (`start` in RTL), gold, in a
          // soft disc.
          PositionedDirectional(
            top: 8,
            start: 8,
            child: _IconDisc(icon: category.badge),
          ),
          // The words: lower right, clear of both the icon and the bar.
          PositionedDirectional(
            start: 10,
            end: 10,
            bottom:
                AdhkarLandingStyle.barHeight + AdhkarLandingStyle.barInset + 6,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  category.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: d.ink,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  category.subtitle,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontSize: 11,
                    color: d.ink.withValues(alpha: 0.82),
                  ),
                ),
              ],
            ),
          ),
          PositionedDirectional(
            start: AdhkarLandingStyle.barInset,
            end: AdhkarLandingStyle.barInset,
            bottom: AdhkarLandingStyle.barInset,
            child: _ActionBar(countLabel: label),
          ),
          if (live)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onTap,
                  splashColor: d.gold.withValues(alpha: 0.12),
                  highlightColor: d.gold.withValues(alpha: 0.06),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
        ],
      ),
    );

    final semantics = <String>[
      category.title,
      category.subtitle,
      ?label,
    ].join('، ');
    return Semantics(
      button: live,
      label: semantics,
      child: ExcludeSemantics(child: card),
    );
  }
}

/// Which way a card's photo is pinned inside its landscape crop.
///
/// Physical (the artwork does not mirror in RTL). Every photo puts its subject
/// on the left, so a value at or below centre keeps it — and **Duas** keeps the
/// leftmost window on purpose: that card must show both hands *and* the white
/// sleeves, which live at the photo's left and bottom (owner, 2026-12-17).
Alignment _cropFor(AdhkarCategoryId id) => switch (id) {
  AdhkarCategoryId.morning => const Alignment(-0.7, 0),
  AdhkarCategoryId.evening => const Alignment(-0.8, -0.2),
  AdhkarCategoryId.sleep => const Alignment(-0.3, 0),
  AdhkarCategoryId.afterPrayer => const Alignment(-0.4, 0),
  AdhkarCategoryId.misc => Alignment.centerLeft,
  AdhkarCategoryId.duas => Alignment.centerLeft,
};

/// The circular category glyph, gold on a translucent deep-green disc.
class _IconDisc extends StatelessWidget {
  const _IconDisc({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarLandingStyle.overlay;
    return Container(
      width: AdhkarLandingStyle.discSize,
      height: AdhkarLandingStyle.discSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: d.bg.withValues(alpha: 0.45),
        border: Border.all(color: d.gold2.withValues(alpha: 0.35), width: 0.8),
      ),
      child: Icon(icon, size: 17, color: d.goldText),
    );
  }
}

/// The floating capsule: the list mark at the **left**, the count immediately
/// to its right, and the gold button at the **right** — the order of the
/// owner's reference design, applied to all six cards (owner, 2026-12-17). A
/// shape, never a footer panel.
class _ActionBar extends StatelessWidget {
  const _ActionBar({this.countLabel});

  final String? countLabel;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarLandingStyle.overlay;
    final label = countLabel;
    return Container(
      height: AdhkarLandingStyle.barHeight,
      decoration: BoxDecoration(
        color: d.bg.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(AdhkarLandingStyle.barRadius),
        border: Border.all(color: d.gold2.withValues(alpha: 0.18), width: 0.8),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        // RTL: the first child sits on the right, so the gold button leads
        // there, the flexible space takes the middle, and the count and list
        // mark land at the left with the count beside the icon.
        children: <Widget>[
          const _GoldButton(),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              // In RTL, `centerEnd` is the physical left: the count hugs the
              // icon side, leaving the breathing room before the button.
              alignment: AlignmentDirectional.centerEnd,
              child: label == null
                  ? const SizedBox.shrink()
                  : Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: d.ink,
                        fontFeatures: const <FontFeature>[
                          FontFeature.tabularFigures(),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 6),
          Icon(
            AdhkarLandingStyle.listIcon,
            size: AdhkarLandingStyle.barIcon,
            color: d.ink.withValues(alpha: 0.9),
          ),
        ],
      ),
    );
  }
}

/// The gold disc with the **right-pointing** arrow inside it.
class _GoldButton extends StatelessWidget {
  const _GoldButton();

  @override
  Widget build(BuildContext context) {
    const d = AdhkarLandingStyle.overlay;
    return Container(
      width: AdhkarLandingStyle.barButton,
      height: AdhkarLandingStyle.barButton,
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: d.gold),
      child: Icon(AdhkarLandingStyle.forwardArrow, size: 17, color: d.bg),
    );
  }
}
