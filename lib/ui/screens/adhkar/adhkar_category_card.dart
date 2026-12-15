import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_style.dart';
import 'package:khatwa/ui/widgets/design/adhkar_icons.dart';
import 'package:material_ui/material_ui.dart';

/// One category tile on the Adhkar grid: the owner's artwork, a circular badge,
/// the name and its promise, and a footer carrying the count and the forward
/// chevron.
///
/// **A card is a button only when it leads somewhere.** With
/// [AdhkarCategoryCard.onTap] set, the card is one button with one recogniser:
/// its `InkWell` owns the tap *and* reports the press, so the ripple, the
/// `.985` press scale over `KhatwaMotion.press` and the accessibility button
/// role all behave exactly as the design asks — and a scroll drag cancels the
/// press instead of leaving the card stuck small. With no callback the card
/// renders identically but is inert: no ripple, no scale, no button role,
/// because a control that goes nowhere is the dead control this app forbids.
class AdhkarCategoryCard extends StatefulWidget {
  /// Creates a category tile.
  const AdhkarCategoryCard({required this.category, this.onTap, super.key});

  /// The category this tile stands for.
  final AdhkarCategoryView category;

  /// Opens the category's adhkar; `null` leaves the card inert (see the class
  /// docs).
  final VoidCallback? onTap;

  @override
  State<AdhkarCategoryCard> createState() => _AdhkarCategoryCardState();
}

class _AdhkarCategoryCardState extends State<AdhkarCategoryCard> {
  /// The card is held down; drives the press scale.
  bool _pressed = false;

  void _setPressed(bool value) {
    if (mounted && _pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final category = widget.category;
    // The overlay palette: this text sits on the owner's photos, so it stays
    // light and its scrims stay dark in light theme too.
    const d = AdhkarStyle.overlay;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final countLabel = adhkarCountLabel(l10n, category);
    final live = widget.onTap != null;

    Widget card = ClipRRect(
      borderRadius: BorderRadius.circular(KhatwaRadii.card),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          AdhkarImageSlotView(
            slot: category.slot,
            alignment: _cropFor(category.id),
            // A near-square card crops a wide photo's sides, so `cover` scales
            // by the *height*: that is the axis worth decoding.
            cacheHeight: (AdhkarStyle.cardHeight * ratio).round(),
          ),
          const Positioned.fill(child: _CardScrims()),
          PositionedDirectional(
            end: 10,
            top: 10,
            child: _Badge(icon: category.badge),
          ),
          PositionedDirectional(
            start: 12,
            end: 12,
            // Anchored above the footer, so a title that wraps to a second line
            // grows upward and can never reach the count.
            bottom: AdhkarStyle.footerHeight + 8,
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
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    height: 1.2,
                    color: d.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  category.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.start,
                  style: TextStyle(
                    fontSize: 12,
                    color: d.ink.withValues(alpha: 0.80),
                  ),
                ),
              ],
            ),
          ),
          PositionedDirectional(
            start: 0,
            end: 0,
            bottom: 0,
            height: AdhkarStyle.footerHeight,
            child: _Footer(countLabel: countLabel),
          ),
          // A 1 dp gold hairline, painted over the artwork and inside the clip.
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(KhatwaRadii.card),
                  border: Border.all(
                    color: d.gold2.withValues(
                      alpha: AdhkarStyle.photoBorderAlpha,
                    ),
                  ),
                ),
              ),
            ),
          ),
          // The tap layer is last on purpose: its Material sits *above* the
          // photo, so the ripple is actually visible (an ink layer under an
          // opaque image is not).
          if (live)
            Positioned.fill(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onTap,
                  onTapDown: (_) => _setPressed(true),
                  onTapUp: (_) => _setPressed(false),
                  onTapCancel: () => _setPressed(false),
                  splashColor: d.gold.withValues(alpha: 0.12),
                  highlightColor: d.gold.withValues(alpha: 0.06),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
        ],
      ),
    );

    if (live) {
      card = AnimatedScale(
        scale: _pressed ? KhatwaMotion.pressScaleStrip : 1,
        duration: KhatwaMotion.press,
        curve: Curves.easeOut,
        child: card,
      );
    }

    final label = <String>[
      category.title,
      category.subtitle,
      if (countLabel != null) countLabel,
    ].join('، ');
    return Semantics(
      button: live,
      label: label,
      child: ExcludeSemantics(child: card),
    );
  }
}

/// Which way a card's photo is pinned inside its near-square crop.
///
/// Every one of the owner's photos puts its subject on the physical left, so
/// the crop is a plain (physical) [Alignment]: the artwork does not mirror in
/// RTL, and the value only ever nudges the picture's own left/right.
Alignment _cropFor(AdhkarCategoryId id) => switch (id) {
  AdhkarCategoryId.morning => const Alignment(-0.7, 0),
  AdhkarCategoryId.evening => const Alignment(-0.8, -0.4),
  AdhkarCategoryId.sleep => const Alignment(-0.3, 0),
  AdhkarCategoryId.afterPrayer => const Alignment(-0.4, 0),
  AdhkarCategoryId.misc => Alignment.centerLeft,
  AdhkarCategoryId.duas => Alignment.centerLeft,
};

/// The circular category badge, top-end of the card.
class _Badge extends StatelessWidget {
  const _Badge({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    return Container(
      width: AdhkarStyle.badgeSize,
      height: AdhkarStyle.badgeSize,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: d.bg.withValues(alpha: 0.55),
        border: Border.all(color: d.gold2.withValues(alpha: 0.30), width: 0.8),
      ),
      child: Icon(icon, size: 20, color: d.goldText),
    );
  }
}

/// The two scrims that keep a card's words readable over any artwork: a
/// vertical one for the text block and the footer, and a horizontal one on the
/// leading half.
class _CardScrims extends StatelessWidget {
  const _CardScrims();

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                d.bg.withValues(alpha: 0),
                d.bg.withValues(alpha: 0.70),
              ],
              stops: const <double>[0.25, 1],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: <Color>[
                d.bg.withValues(alpha: 0.45),
                d.bg.withValues(alpha: 0),
              ],
              stops: const <double>[0, 0.6],
            ),
          ),
        ),
      ],
    );
  }
}

/// The card's footer strip: the count at the start, the gold chevron at the
/// end.
///
/// When there is no honest count the strip shows the chevron alone — never a
/// number nobody can vouch for.
class _Footer extends StatelessWidget {
  const _Footer({this.countLabel});

  final String? countLabel;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    final label = countLabel;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: d.bg.withValues(alpha: AdhkarStyle.footerScrimAlpha),
        border: Border(
          top: BorderSide(color: d.gold2.withValues(alpha: 0.25), width: 0.8),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: <Widget>[
            if (label != null) ...<Widget>[
              Icon(
                AdhkarIcons.count,
                size: 18,
                color: d.ink.withValues(alpha: 0.85),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: d.ink,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
            ],
            const Spacer(),
            const _ChevronDisc(),
          ],
        ),
      ),
    );
  }
}

/// The gold disc with the forward (left-pointing) chevron.
class _ChevronDisc extends StatelessWidget {
  const _ChevronDisc();

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    return Container(
      width: AdhkarStyle.chevronSize,
      height: AdhkarStyle.chevronSize,
      alignment: Alignment.center,
      // Not `const` on purpose: `d.gold`/`d.bg` are properties of a const
      // object, and a property access is not a constant expression.
      decoration: BoxDecoration(shape: BoxShape.circle, color: d.gold),
      child: Icon(AdhkarIcons.chevron, size: 16, color: d.bg),
    );
  }
}
