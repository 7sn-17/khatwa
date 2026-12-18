import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Per-card footer: two equal halves. The counter starts at **0** and each tap
/// adds one; at `count == total` the card is complete, and one more tap returns
/// it to 0. The control is never disabled, because the reset is part of the
/// cycle.
class AdhkarCardFooter extends StatelessWidget {
  const AdhkarCardFooter({
    super.key,
    required this.itemId,
    required this.count,
    required this.total,
    required this.palette,
    required this.onRepeat,
    required this.onShare,
  });

  final String itemId;
  final int count;
  final int total;
  final AdhkarPalette palette;
  final VoidCallback onRepeat;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final complete = count >= total;
    return Material(
      color: palette.footer,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: palette.divider, width: 0.8)),
        ),
        child: SizedBox(
          height: AdhkarStyles.footerHeight,
          child: Row(
            textDirection: TextDirection.rtl,
            children: [
              Expanded(
                child: InkWell(
                  key: ValueKey('repeat_$itemId'),
                  onTap: onRepeat,
                  splashColor: palette.gold.withValues(alpha: 40 / 255),
                  highlightColor: palette.gold.withValues(alpha: 20 / 255),
                  child: Center(
                    child: Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 2,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(Lu.rotateCw, size: 22, color: palette.softGold),
                        Text(
                          'التكرار',
                          style: AdhkarStyles.footerLabel(palette),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          textDirection: TextDirection.rtl,
                          children: [
                            if (complete)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  end: 3,
                                ),
                                child: Icon(
                                  Lu.check,
                                  size: 16,
                                  color: palette.progressFill,
                                ),
                              ),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 160),
                              transitionBuilder: (c, a) =>
                                  ScaleTransition(scale: a, child: c),
                              child: Text(
                                '$count',
                                key: ValueKey<int>(count),
                                style: AdhkarStyles.footerCount(palette),
                              ),
                            ),
                            Text(
                              ' / $total',
                              style: AdhkarStyles.footerTotal(palette),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Container(width: 1, height: 28, color: palette.divider),
              Expanded(
                child: InkWell(
                  key: ValueKey('share_$itemId'),
                  onTap: onShare,
                  splashColor: palette.gold.withValues(alpha: 40 / 255),
                  highlightColor: palette.gold.withValues(alpha: 20 / 255),
                  child: Center(
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      textDirection: TextDirection.rtl,
                      children: [
                        Icon(Lu.share2, size: 21, color: palette.softGold),
                        const SizedBox(width: 8),
                        Text(
                          'مشاركة',
                          style: AdhkarStyles.footerLabel(palette),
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
