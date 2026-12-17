/// One remembrance card: a ground, an optional landscape and ornament, the real
/// remembrance as a [Text], a completion mark, and the footer.
///
/// The card is entirely Flutter-drawn except for the two approved PNG layers,
/// which are absent in this checkout (see [AdhkarAssets]). Nothing opaque is
/// painted behind them, and the thin gold border is the card's own.
library;

import 'dart:math' as math;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_artwork.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card_footer.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_completion_mark.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:material_ui/material_ui.dart';

/// One remembrance card.
class AdhkarCard extends StatelessWidget {
  /// Creates a card.
  const AdhkarCard({
    required this.item,
    required this.remaining,
    required this.fontSize,
    required this.isNight,
    required this.onRepeat,
    required this.onShare,
    super.key,
  });

  /// The remembrance this card shows.
  final AdhkarItem item;

  /// How many repetitions are left; zero means complete.
  final int remaining;

  /// The member's chosen dhikr size.
  final double fontSize;

  /// Whether the night artwork is used.
  final bool isNight;

  /// Called when the repetition half is tapped.
  final VoidCallback onRepeat;

  /// Called when the share half is tapped.
  final VoidCallback onShare;

  /// Whether every repetition has been said.
  bool get completed => remaining <= 0;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final landscape = AdhkarAssets.available
            ? AdhkarAssets.landscapeHeight(width)
            : 0.0;
        final textBottom = math.max(
          landscape * AdhkarGeometry.landscapeTextClearance + 18,
          AdhkarGeometry.footerHeight + 12,
        );
        return Container(
          decoration: BoxDecoration(
            color: completed ? AdhkarColors.cardDone(t) : AdhkarColors.card(t),
            borderRadius: BorderRadius.circular(AdhkarGeometry.cardRadius),
            border: Border.all(
              color: completed
                  ? AdhkarColors.borderDone(t)
                  : AdhkarColors.border(t),
              width: completed
                  ? AdhkarGeometry.borderWidthDone
                  : AdhkarGeometry.borderWidth,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AdhkarGeometry.innerRadius),
            child: Stack(
              children: <Widget>[
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AdhkarLandscape(
                    width: width,
                    isNight: isNight,
                    completed: completed,
                  ),
                ),
                if (AdhkarAssets.available)
                  Positioned(
                    top: 0,
                    left: 0,
                    child: AdhkarOrnament(cardWidth: width, isNight: isNight),
                  ),
                Padding(
                  padding: EdgeInsetsDirectional.only(
                    start: AdhkarGeometry.textSide,
                    end: AdhkarGeometry.textSide,
                    top: AdhkarGeometry.textTop,
                    bottom: textBottom,
                  ),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: landscape + 24),
                    child: Align(
                      alignment: Alignment.center,
                      child: Text(
                        item.text,
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.rtl,
                        style: AdhkarStyles.dhikr(
                          fontSize,
                          completed
                              ? AdhkarColors.textDone(t)
                              : AdhkarColors.text(t),
                        ),
                      ),
                    ),
                  ),
                ),
                if (completed)
                  const Positioned(
                    top: 8,
                    right: 8,
                    child: AdhkarCompletionMark(),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: AdhkarCardFooter(
                    remaining: remaining,
                    onRepeat: onRepeat,
                    onShare: onShare,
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
