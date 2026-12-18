import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Per-card footer: two EQUAL halves with a thin divider.
/// Physical layout (RTL screen): SHARE on the LEFT, REPETITION on the RIGHT.
/// In an RTL Row the first child sits on the right, so repetition is first.
class AdhkarCardFooter extends StatelessWidget {
  const AdhkarCardFooter({
    super.key,
    required this.itemId,
    required this.remaining,
    required this.total,
    required this.palette,
    required this.onRepeat,
    required this.onShare,
  });

  final String itemId;
  final int remaining;
  final int total;
  final AdhkarPalette palette;
  final VoidCallback onRepeat;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final done = remaining == 0;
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
              // RIGHT half: repetition
              Expanded(
                child: InkWell(
                  key: ValueKey('repeat_$itemId'),
                  onTap: done ? null : onRepeat,
                  splashColor: palette.gold.withValues(alpha: 40 / 255),
                  highlightColor: palette.gold.withValues(alpha: 20 / 255),
                  child: Center(
                    // A narrow phone or a large font wraps the count onto a
                    // second line instead of overflowing the fixed footer.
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
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 180),
                              transitionBuilder: (c, a) =>
                                  ScaleTransition(scale: a, child: c),
                              child: Text(
                                '$remaining',
                                key: ValueKey(remaining),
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
              // LEFT half: share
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
