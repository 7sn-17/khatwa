import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_card_footer.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_completion_mark.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:material_ui/material_ui.dart';

class AdhkarCard extends StatelessWidget {
  const AdhkarCard({
    super.key,
    required this.item,
    required this.count,
    required this.fontSize,
    required this.palette,
    required this.variant,
    required this.onRepeat,
    required this.onShare,
  });

  final AdhkarItem item;
  final int count;
  final double fontSize;
  final AdhkarPalette palette;
  final AdhkarVariant variant;
  final VoidCallback onRepeat;
  final VoidCallback onShare;

  bool get completed => count >= item.repeat;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(AdhkarStyles.cardRadius);
    return AnimatedContainer(
      duration: const Duration(milliseconds: 250),
      decoration: BoxDecoration(
        color: completed ? palette.cardCompleted : palette.card,
        borderRadius: radius,
        border: Border.all(
          color: completed
              ? palette.gold
              : palette.goldHairline.withValues(alpha: 190 / 255),
          width: AdhkarStyles.cardBorderWidth,
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AdhkarStyles.cardRadius - 1),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _body(),
            AdhkarCardFooter(
              itemId: item.id,
              count: count,
              total: item.repeat,
              palette: palette,
              onRepeat: onRepeat,
              onShare: onShare,
            ),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final landH = w * AdhkarAssets.landscapeHeightRatio;
        final ornW = w * AdhkarAssets.ornamentWidthFactor;
        return Stack(
          children: [
            // Decorative layers: real PNG alpha, behind the text, unstretched.
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                child: Opacity(
                  opacity: completed ? 0.45 : 0.6,
                  child: Image.asset(
                    AdhkarAssets.landscape(variant),
                    fit: BoxFit.fitWidth,
                    cacheWidth: (w * dpr).round(),
                    alignment: Alignment.bottomCenter,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              width: ornW,
              child: IgnorePointer(
                child: Opacity(
                  opacity: 0.85,
                  child: Image.asset(
                    AdhkarAssets.cornerOrnament(variant),
                    fit: BoxFit.fitWidth,
                    cacheWidth: (ornW * dpr).round(),
                    alignment: Alignment.topLeft,
                    errorBuilder: (context, error, stackTrace) =>
                        const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
            // Real Flutter text. Bottom padding keeps it clear of the hills.
            Padding(
              padding: EdgeInsets.fromLTRB(44, 30, 44, landH * 0.45 + 18),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: landH + 24),
                child: Center(
                  child: Text(
                    item.text,
                    key: ValueKey('text_${item.id}'),
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    softWrap: true,
                    style: AdhkarStyles.adhkarText(
                      palette,
                      fontSize: fontSize,
                      completed: completed,
                    ),
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              top: 10,
              end: 10,
              child: AdhkarCompletionMark(palette: palette, visible: completed),
            ),
          ],
        );
      },
    );
  }
}
