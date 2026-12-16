/// The Azkar Lab hero: a wide, full-bleed landscape banner with the page's
/// title, its supporting line, and the **daily remembrance** floating in a
/// circle near the bottom — tappable, and the way into the detail sheet
/// (owner, 2026-12-17).
library;

import 'package:khatwa/features/adhkar_preview/lab/lab_content.dart';
import 'package:khatwa/features/adhkar_preview/lab/lab_style.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:material_ui/material_ui.dart';

/// The lab's hero banner.
class LabHero extends StatelessWidget {
  /// Creates the banner.
  const LabHero({
    required this.dhikr,
    required this.onOpenDhikr,
    this.imageSlot = AdhkarImageSlot.image01,
    super.key,
  });

  /// Today's remembrance, shown in the floating circle.
  final LabDhikr dhikr;

  /// Opens the remembrance's detail sheet.
  final VoidCallback onOpenDhikr;

  /// The artwork behind the banner (the day/night switch drives this).
  final AdhkarImageSlot imageSlot;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    const d = LabStyle.overlay;
    final ratio = MediaQuery.devicePixelRatioOf(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height = (width * LabStyle.heroRatio).clamp(
          LabStyle.heroMin,
          LabStyle.heroMax,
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
              const LabScrims(),
              // Title and its supporting line, upper right, generous left inset
              // so the circle below never collides with them.
              PositionedDirectional(
                start: LabStyle.circleSize * 0.94,
                end: 20,
                top: narrow ? 20 : 26,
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
                          fontSize: narrow ? 30 : 36,
                          fontWeight: FontWeight.w700,
                          height: 1.15,
                          color: d.ink,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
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
              // The daily remembrance, near the bottom on the free side.
              PositionedDirectional(
                // `end` is the physical LEFT in RTL: the free side of the
                // banner, clear of the title and its line.
                // clear of the title and its line.
                end: 16,
                bottom: 16,
                child: _DhikrCircle(
                  key: LabStyle.dhikrCircleKey,
                  dhikr: dhikr,
                  onTap: onOpenDhikr,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// The floated circular remembrance: a translucent deep-green disc, a delicate
/// gold ring, the excerpt centred, and the source when one is known.
class _DhikrCircle extends StatelessWidget {
  const _DhikrCircle({required this.dhikr, required this.onTap, super.key});

  final LabDhikr dhikr;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const d = LabStyle.overlay;
    final source = dhikr.source;
    return Semantics(
      button: true,
      label: dhikr.text,
      child: ClipOval(
        child: Material(
          color: d.bg.withValues(alpha: 0.55),
          child: InkWell(
            onTap: onTap,
            child: Container(
              width: LabStyle.circleSize,
              height: LabStyle.circleSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: d.gold2.withValues(alpha: 0.42),
                  width: 1,
                ),
              ),
              padding: const EdgeInsets.all(14),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Flexible(
                    child: Text(
                      dhikrExcerpt(dhikr.text, maxChars: 46),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                        color: d.ink,
                      ),
                    ),
                  ),
                  if (source != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Text(
                      source,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 9, color: d.goldText),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
