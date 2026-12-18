/// The Azkar Lab hero: a wide, full-bleed landscape banner with the page's
/// title, its supporting line, a mosque-ornament divider, and the **daily
/// remembrance** as a horizontal capsule at the bottom of the text side
/// (owner, 2026-12-17).
library;

import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_content.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_landing_style.dart';
import 'package:material_ui/material_ui.dart';

/// The lab's hero banner.
class AdhkarLandingHero extends StatelessWidget {
  /// Creates the banner.
  const AdhkarLandingHero({
    required this.dhikr,
    required this.onOpenDhikr,
    this.imageSlot = AdhkarImageSlot.image01,
    super.key,
  });

  /// Today's remembrance, shown in the capsule.
  final AdhkarDailyDhikr dhikr;

  /// Opens the remembrance's detail sheet.
  final VoidCallback onOpenDhikr;

  /// The artwork behind the banner (the day/night switch drives this).
  final AdhkarImageSlot imageSlot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const d = AdhkarLandingStyle.overlay;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final topInset = MediaQuery.paddingOf(context).top;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = (width * AdhkarLandingStyle.heroRatio).clamp(
          AdhkarLandingStyle.heroMin,
          AdhkarLandingStyle.heroMax,
        );
        final narrow = width < 360;
        return SizedBox(
          height: height,
          width: double.infinity,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              AdhkarImageSlotView(
                slot: imageSlot,
                // The mosque sits on the physical left in both hero artworks.
                alignment: Alignment.centerLeft,
                cacheWidth: (width * ratio).round(),
              ),
              const AdhkarLandingScrims(),
              // Title, supporting line and the ornament, hard against the
              // start (the physical right in RTL) — a right-aligned block, not
              // a centred one.
              PositionedDirectional(
                top: topInset + (narrow ? 16 : 22),
                start: AdhkarLandingStyle.heroTextInset,
                width: width * AdhkarLandingStyle.heroTextWidthFactor,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text(
                        l10n.adhkar,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.start,
                        style: TextStyle(
                          fontSize: narrow ? 38 : 46,
                          fontWeight: FontWeight.w700,
                          height: 1.12,
                          color: d.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    // The supporting line and its ornament share the phrase's
                    // own width: `IntrinsicWidth` shrinks the column to the
                    // text, so the line stops with the phrase rather than
                    // spanning the whole text block (owner, 2026-12-17).
                    IntrinsicWidth(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          Text(
                            l10n.adhkarHeroTagline,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.start,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w400,
                              height: 1.5,
                              color: d.ink.withValues(alpha: 0.92),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              // The daily remembrance: a capsule at the bottom, on the same
              // text side, clear of the title block above it.
              PositionedDirectional(
                bottom: AdhkarLandingStyle.dhikrPillInset,
                start: AdhkarLandingStyle.heroTextInset,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width * 0.7),
                  child: _DhikrPill(
                    key: AdhkarLandingStyle.dhikrPillKey,
                    dhikr: dhikr,
                    onTap: onOpenDhikr,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The daily remembrance as a compact horizontal capsule: a gold marker on the
/// text side, the excerpt on the other, and a translucent deep-green ground
/// with the same hairline the cards' bars use. The excerpt is set one step
/// larger than the old circle's so it fills more of the capsule's width while
/// keeping its weight, colour and right-side alignment (owner, 2026-12-17).
class _DhikrPill extends StatelessWidget {
  const _DhikrPill({required this.dhikr, required this.onTap, super.key});

  final AdhkarDailyDhikr dhikr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarLandingStyle.overlay;
    return Semantics(
      button: true,
      label: dhikr.text,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AdhkarLandingStyle.barRadius),
          child: Container(
            height: AdhkarLandingStyle.barHeight,
            constraints: const BoxConstraints(minWidth: 120),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: d.bg.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(AdhkarLandingStyle.barRadius),
              border: Border.all(
                color: d.gold2.withValues(alpha: 0.28),
                width: 0.8,
              ),
            ),
            // RTL: the first child sits on the right, so the gold marker leads
            // there and the excerpt occupies the capsule's left side.
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: d.gold2,
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    dhikrExcerpt(dhikr.text, maxChars: 46),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.start,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: d.ink,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
