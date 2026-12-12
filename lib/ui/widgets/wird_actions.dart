import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/models/ui_models.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The wird card's five states, decided in ONE place.
///
/// The Today tab and a group's الورد tab both ask [wirdCardState] what to show
/// and then draw the same [WirdActionBlock], so the two screens can never
/// disagree about what a finished wird, a waiting bid or a finished bid looks
/// like.
enum WirdCardState {
  /// Nothing has been finished today: «أنهيت وردي».
  fresh,

  /// A bid is placed and the wird is still open: finishing does both at once.
  bidBeforeFinish,

  /// The wird is finished, no bid was placed: the thanks box, with the points
  /// the server already granted.
  doneNoBid,

  /// The wird is finished and a bid is placed but not confirmed: the thanks box
  /// shrinks and «أنهيت مزايدتي» sits beside it.
  bidPending,

  /// The wird and the bid are both finished: one merged box, and «تراجع» undoes
  /// both.
  allDone,
}

/// Which of the five states [view] is in.
///
/// [finished] is the screen's own optimistic flag on top of the server's state:
/// a finish is queued offline (PRD §15.4), so the box has to appear before the
/// server has answered.
WirdCardState wirdCardState(TodayWirdView view, {required bool finished}) {
  final hasBid = view.bidPages > 0;
  if (!finished) {
    return hasBid ? WirdCardState.bidBeforeFinish : WirdCardState.fresh;
  }
  if (!hasBid) return WirdCardState.doneNoBid;
  // Anything still open is a step still owed: a day can hold several sessions,
  // and the confirmed ones must not hide the one that is not.
  return view.bidPages > view.bidAwarded
      ? WirdCardState.bidPending
      : WirdCardState.allDone;
}

/// Everything the wird card does, as one widget shared by both screens: the
/// finish button, the thanks box (with «تراجع» inside it, always), the
/// «أنهيت مزايدتي» step beside it, and the read / bid row under them.
///
/// The points shown are the server's own number for today
/// ([TodayWirdView.pointsEarned] — the day's total from the ledger, which
/// already includes a confirmed bid's pages and bonus). Nothing is added up
/// here, so a bid can never be counted twice.
class WirdActionBlock extends StatelessWidget {
  /// Creates the block.
  const WirdActionBlock({
    required this.view,
    required this.finished,
    required this.undoing,
    required this.finishingBid,
    required this.biddingOn,
    required this.onFinish,
    required this.onUndo,
    required this.onBid,
    required this.onFinishBid,
    required this.onReadNow,
    super.key,
  });

  /// Today's wird, as the server described it.
  final TodayWirdView view;

  /// The screen's own «finished» (optimistic while an offline finish syncs).
  final bool finished;

  /// The thanks box is rewinding out.
  final bool undoing;

  /// The bid confirmation is in flight: its button is dead and says so.
  final bool finishingBid;

  /// The shown group's own bidding switch — off hides the bid controls.
  final bool biddingOn;

  /// The wird's finish button. In [WirdCardState.bidBeforeFinish] the screen
  /// also confirms the bid, so one press ends in [WirdCardState.allDone].
  final VoidCallback onFinish;

  /// «تراجع». In [WirdCardState.allDone] the server releases the bid with the
  /// wird, so this returns the member to the very start.
  final VoidCallback onUndo;

  final VoidCallback onBid;
  final VoidCallback onFinishBid;
  final VoidCallback onReadNow;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = wirdCardState(view, finished: finished);
    final bidPages = view.bidPages;
    final bidLabel = bidPages > 0 ? l10n.bidded(bidPages) : l10n.bid;

    /// The read / bid row that closes the card in every state.
    Widget bottomRow() => Row(
      children: <Widget>[
        if (biddingOn) ...<Widget>[
          Expanded(
            child: _SoftButton(
              label: bidLabel,
              icon: LucideIcons.circlePlus,
              onPressed: onBid,
            ),
          ),
          const SizedBox(width: 8),
        ],
        Expanded(
          child: _SoftButton(
            label: l10n.readNow,
            icon: LucideIcons.bookOpen,
            onPressed: onReadNow,
          ),
        ),
      ],
    );

    Widget thanksBox(String title, String? sub) =>
        _DonePill(title: title, sub: sub, undoing: undoing, onUndo: onUndo);

    return switch (state) {
      WirdCardState.fresh => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _GoldActionButton(label: l10n.finishWird, onPressed: onFinish),
          const SizedBox(height: 7),
          bottomRow(),
        ],
      ),
      WirdCardState.bidBeforeFinish => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _GoldActionButton(label: l10n.finishWirdAndBid, onPressed: onFinish),
          const SizedBox(height: 7),
          bottomRow(),
        ],
      ),
      WirdCardState.doneNoBid => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          thanksBox(
            l10n.wirdFinishedTitle,
            l10n.pointsEarnedToday(view.pointsEarned),
          ),
          const SizedBox(height: 7),
          bottomRow(),
        ],
      ),
      WirdCardState.bidPending => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          // The thanks box and the bid's own step share a row **only when the
          // row can actually hold both**. Measured, not guessed: the labels are
          // laid out with the member's own text scale, so a large system font
          // moves the step to its own row instead of squeezing «أنهيت وردك»
          // into a letter-wide column.
          LayoutBuilder(
            builder: (context, constraints) {
              final thanks = thanksBox(l10n.wirdDoneShort, null);
              final step = _PendingBidButton(
                busy: finishingBid,
                onPressed: onFinishBid,
              );
              if (constraints.maxWidth >= _sideBySideWidth(context, l10n)) {
                return Row(
                  children: <Widget>[
                    Expanded(child: thanks),
                    const SizedBox(width: 8),
                    step,
                  ],
                );
              }
              // Completion first and full width; the step gets its own row.
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[thanks, const SizedBox(height: 7), step],
              );
            },
          ),
          const SizedBox(height: 7),
          bottomRow(),
        ],
      ),
      WirdCardState.allDone => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          thanksBox(
            l10n.wirdDoneWithBid,
            l10n.pointsEarnedToday(view.pointsEarned),
          ),
          const SizedBox(height: 7),
          bottomRow(),
        ],
      ),
    };
  }
}

/// The gold finish button (HTML `.btn.gold.hero-finish`): a 145° gold gradient,
/// dark-brown label, a check glyph, 52px tall.
class _GoldActionButton extends StatelessWidget {
  const _GoldActionButton({required this.label, required this.onPressed});

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return KhatwaPressScale(
      child: InkWell(
        key: const ValueKey<String>('finishWird'),
        onTap: onPressed,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: <Color>[Color(0xFFD9B45C), KhatwaColors.gold],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(
                LucideIcons.circleCheck,
                size: 20,
                color: Color(0xFF3D2C05),
              ),
              const SizedBox(width: 7),
              Text(
                label,
                style: const TextStyle(
                  color: Color(0xFF3D2C05),
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  fontFamily: AppTheme.fontFamily,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The thanks box (HTML `.done-box`): white 14% on the hero card, the badge,
/// the two lines, and «تراجع» **inside** it — never as a separate button.
class _DonePill extends StatelessWidget {
  const _DonePill({
    required this.title,
    required this.sub,
    required this.undoing,
    required this.onUndo,
  });

  final String title;
  final String? sub;
  final bool undoing;
  final VoidCallback onUndo;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final subText = sub;
    return AnimatedOpacity(
      opacity: undoing ? 0 : 1,
      duration: const Duration(milliseconds: 380),
      child: AnimatedScale(
        scale: undoing ? 0.96 : 1,
        duration: const Duration(milliseconds: 380),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: <Widget>[
              const Icon(
                LucideIcons.badgeCheck,
                size: 22,
                color: Color(0xFFE7C26E),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        fontFamily: AppTheme.fontFamily,
                      ),
                    ),
                    if (subText != null)
                      Text(
                        subText,
                        style: const TextStyle(
                          // HTML .done-sub: #cfe8dd, 12.5px.
                          color: Color(0xFFCFE8DD),
                          fontSize: 12.5,
                          fontFamily: AppTheme.fontFamily,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              KhatwaPressScale(
                child: InkWell(
                  key: const ValueKey<String>('undo'),
                  onTap: onUndo,
                  borderRadius: BorderRadius.circular(99),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 9,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          LucideIcons.undo2,
                          size: 16,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          l10n.undo,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontFamily: AppTheme.fontFamily,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «أنهيت مزايدتي» — the bid's own step, beside the shrunk thanks box.
///
/// It goes dead and says «جارٍ…» while the server is confirming, so the press
/// cannot be sent twice.
class _PendingBidButton extends StatelessWidget {
  const _PendingBidButton({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return KhatwaPressScale(
      child: Material(
        color: KhatwaColors.gold,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const ValueKey<String>('finishBid'),
          onTap: busy ? null : onPressed,
          child: Container(
            constraints: const BoxConstraints(minHeight: 46),
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                const Icon(
                  LucideIcons.clock,
                  size: 16,
                  color: Color(0xFF3D2C05),
                ),
                const SizedBox(width: 6),
                Text(
                  busy ? l10n.bidPlacingBusy : l10n.finishBidNow,
                  style: const TextStyle(
                    color: Color(0xFF3D2C05),
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    fontFamily: AppTheme.fontFamily,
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

/// A soft white-14% button on the hero card (HTML `.hero-soft`).
class _SoftButton extends StatelessWidget {
  const _SoftButton({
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
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 46),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Icon(icon, size: 18, color: Colors.white),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The width the thanks box and the bid step need to sit side by side.
///
/// Measured with the member's own text scale rather than a fixed breakpoint:
/// the labels are the only part that grows with the system font size, and the
/// chrome is the two widgets' own — `_DonePill`'s 12px padding, the badge and
/// its gap, the gap before the undo pill and the pill itself, and
/// `_PendingBidButton`'s 14px padding, clock and gap. When the available width
/// cannot reach this, the step moves under the thanks box instead of squeezing
/// «أنهيت وردك» into a letter-wide column.
double _sideBySideWidth(BuildContext context, AppLocalizations l10n) {
  final scaler = MediaQuery.textScalerOf(context);
  final direction = Directionality.of(context);

  double widthOf(String text, TextStyle style) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
      textScaler: scaler,
      maxLines: 1,
    )..layout();
    return painter.width;
  }

  const titleStyle = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w700,
    fontFamily: AppTheme.fontFamily,
  );
  const undoStyle = TextStyle(fontSize: 12.5, fontFamily: AppTheme.fontFamily);
  const stepStyle = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w700,
    fontFamily: AppTheme.fontFamily,
  );

  // The step's label changes while it is confirming; measure the longer of the
  // two so the layout cannot jump between the two arrangements mid-request.
  final stepLabel = <String>[
    l10n.finishBidNow,
    l10n.bidPlacingBusy,
  ].map((text) => widthOf(text, stepStyle)).reduce((a, b) => a > b ? a : b);

  // `_DonePill`: 12+12 padding, badge 22, gap 10, gap 8, undo pill
  // (13+13 padding, icon 16, gap 6). `_PendingBidButton`: 14+14 padding,
  // clock 16, gap 6.
  const doneChrome = 12.0 + 12 + 22 + 10 + 8 + 13 + 13 + 16 + 6;
  const stepChrome = 14.0 + 14 + 16 + 6;
  const gap = 8.0;
  // Side by side is chosen only when it fits **comfortably**, not exactly.
  const comfort = 10.0;

  return widthOf(l10n.wirdDoneShort, titleStyle) +
      widthOf(l10n.undo, undoStyle) +
      stepLabel +
      doneChrome +
      stepChrome +
      gap +
      comfort;
}
