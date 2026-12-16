import 'dart:async';

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_image_slots.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_ornament.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_period.dart';
import 'package:khatwa/ui/screens/adhkar/adhkar_style.dart';
import 'package:material_ui/material_ui.dart';

/// The Adhkar hero: the page's own title and its supporting phrase over the
/// owner's artwork, the gold ornament, and the verse in its own chip.
///
/// The banner carries **both** text lines (owner, 2026-12-16): «الأذكار» as the
/// heading, in the design system's own `screenTitle` — the very style the
/// separate heading used before — with the tagline beneath it, smaller and
/// quieter. So the title is part of the artwork rather than a label standing
/// above it, and it is the screen's only `Semantics(header: true)`: the hero is
/// its one home, and no second «الأذكار» is drawn anywhere else.
///
/// The widget owns its own day/night artwork, because that is a fact about the
/// picture and nothing else on the screen needs it: it decides once at first
/// build, re-decides when the app is resumed, and arms exactly one timer for
/// the next 05:00 / 18:00 Damascus boundary — cancelled in `dispose`. Only the
/// artwork cross-fades (over `KhatwaMotion.view`, and instantly under reduced
/// motion); the two text lines and the verse never move, and the switcher is
/// keyed by the slot so an unrelated rebuild cannot re-trigger a fade.
class AdhkarHeroCard extends StatefulWidget {
  /// Creates the hero card.
  const AdhkarHeroCard({
    this.daySlot = AdhkarImageSlot.image01,
    this.nightSlot = AdhkarImageSlot.image08,
    super.key,
  });

  /// The artwork shown between 05:00 and 18:00 Damascus.
  final AdhkarImageSlot daySlot;

  /// The artwork shown between 18:00 and 05:00 Damascus.
  final AdhkarImageSlot nightSlot;

  @override
  State<AdhkarHeroCard> createState() => _AdhkarHeroCardState();
}

class _AdhkarHeroCardState extends State<AdhkarHeroCard>
    with WidgetsBindingObserver {
  /// The artwork for the moment this build belongs to.
  late AdhkarImageSlot _slot = _slotFor(DateTime.now());

  /// Fires at the next day/night boundary. Cancelled in [dispose].
  Timer? _boundary;

  AdhkarImageSlot _slotFor(DateTime now) =>
      isNightNow(now) ? widget.nightSlot : widget.daySlot;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _armBoundary();
  }

  @override
  void dispose() {
    _boundary?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // A phone that sat in a pocket across the boundary must not come back
    // to yesterday's sky.
    if (state == AppLifecycleState.resumed) _redecide();
  }

  /// Re-reads the clock, then re-arms the boundary from the new moment.
  void _redecide() {
    final slot = _slotFor(DateTime.now());
    if (slot != _slot) setState(() => _slot = slot);
    _armBoundary();
  }

  /// One timer, always the *next* boundary. The extra second keeps it from
  /// firing a hair before the boundary and re-arming to a zero-length wait.
  void _armBoundary() {
    _boundary?.cancel();
    _boundary = Timer(
      untilHeroPeriodChange(DateTime.now()) + const Duration(seconds: 1),
      _redecide,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // The overlay palette: text on the owner's photos stays light and the
    // scrims stay dark in light theme too (see [AdhkarStyle.overlay]).
    const d = AdhkarStyle.overlay;
    final reduce = MediaQuery.disableAnimationsOf(context);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final narrow = width < 360;
        final tiny = width < 320;
        return ConstrainedBox(
          // A **minimum**, like every Khatwa card: the hero is 190 tall at the
          // design's own text scale and grows rather than clipping when the
          // member's font is large.
          constraints: const BoxConstraints(minHeight: AdhkarStyle.heroHeight),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(KhatwaRadii.panel),
            child: Stack(
              children: <Widget>[
                Positioned.fill(
                  child: AnimatedSwitcher(
                    duration: reduce ? Duration.zero : KhatwaMotion.view,
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: AdhkarImageSlotView(
                      key: ValueKey<AdhkarImageSlot>(_slot),
                      slot: _slot,
                      // The mosque sits on the physical left in both hero
                      // artworks, so one crop serves day and night.
                      alignment: Alignment.centerLeft,
                      cacheWidth: width.isFinite
                          ? (width * ratio).round()
                          : null,
                    ),
                  ),
                ),
                const Positioned.fill(child: _HeroScrim()),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SizedBox(
                        // The text lives in the leading 62 %; the scrim keeps
                        // the rest of the photo legible and uncluttered.
                        width: width * 0.62,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            // The page's own title, in its upper text area. The
                            // style is the same token the standalone heading
                            // used, so the identity is unchanged — only its
                            // home moved inside the banner.
                            Semantics(
                              header: true,
                              child: Text(
                                l10n.adhkar,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.start,
                                style: KhatwaText.screenTitle(d.ink),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // The supporting phrase, under the title: a second
                            // line, never a second headline.
                            Text(
                              l10n.adhkarHeroTagline,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.start,
                              style: TextStyle(
                                fontSize: narrow ? 14 : 15,
                                fontWeight: FontWeight.w500,
                                height: 1.45,
                                color: d.ink.withValues(alpha: 0.94),
                              ),
                            ),
                            if (!tiny) ...<Widget>[
                              const SizedBox(height: 10),
                              AdhkarOrnamentDivider(
                                color: d.gold,
                                lineAlpha: 0.6,
                                diamondSize: 6,
                              ),
                            ],
                            const SizedBox(height: 14),
                            _VerseChip(
                              verse: l10n.adhkarHeroVerse,
                              source: l10n.adhkarHeroVerseSource,
                              maxLines: tiny ? 3 : 2,
                            ),
                          ],
                        ),
                      ),
                      const Spacer(),
                    ],
                  ),
                ),
                // A 1 dp gold hairline, painted last so it sits exactly on the
                // card's edge, inside the clip.
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(KhatwaRadii.panel),
                        border: Border.all(
                          color: d.gold2.withValues(
                            alpha: AdhkarStyle.photoBorderAlpha,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The two scrims that make the tagline and the verse readable over any of the
/// artwork: a horizontal one that darkens the text side, and a shallow band at
/// the bottom for the verse chip.
class _HeroScrim extends StatelessWidget {
  const _HeroScrim();

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.centerStart,
              end: AlignmentDirectional.centerEnd,
              colors: <Color>[
                d.bg.withValues(alpha: 0.88),
                d.bg.withValues(alpha: 0.55),
                d.bg.withValues(alpha: 0),
              ],
              stops: const <double>[0, 0.55, 1],
            ),
          ),
        ),
        PositionedDirectional(
          start: 0,
          end: 0,
          bottom: 0,
          height: 40,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.bottomCenter,
                end: Alignment.topCenter,
                colors: <Color>[
                  d.bg.withValues(alpha: 0.35),
                  d.bg.withValues(alpha: 0),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The verse, and where it comes from, in their own quiet chip.
class _VerseChip extends StatelessWidget {
  const _VerseChip({
    required this.verse,
    required this.source,
    required this.maxLines,
  });

  final String verse;
  final String source;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    const d = AdhkarStyle.overlay;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: d.bg.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: d.gold2.withValues(alpha: 0.22), width: 0.8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            verse,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.start,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              height: 1.6,
              color: d.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            source,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: KhatwaText.statLabel(d.ink.withValues(alpha: 0.75)),
          ),
        ],
      ),
    );
  }
}
