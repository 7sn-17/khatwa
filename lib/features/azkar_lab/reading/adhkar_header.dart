import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Compact header. Title/subtitle are real text; artwork is a swappable image.
class AdhkarHeader extends StatelessWidget {
  const AdhkarHeader({
    super.key,
    required this.title,
    required this.palette,
    this.subtitle,
    this.imageAsset = AdhkarAssets.collectionPlaceholder,
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final String imageAsset;
  final AdhkarPalette palette;
  final VoidCallback? onBack;

  static const double height = 190;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    return SizedBox(
      height: height + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(
            imageAsset,
            fit: BoxFit.cover,
            alignment: Alignment.center,
            errorBuilder: (context, error, stackTrace) =>
                ColoredBox(color: palette.card),
          ),
          // scrim: legibility for the title + soft blend into the page colour
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  palette.headerScrim.withValues(alpha: 90 / 255),
                  palette.headerScrim.withValues(alpha: 60 / 255),
                  palette.headerScrim,
                ],
                stops: const [0, 0.55, 1],
              ),
            ),
          ),
          Positioned(
            top: top + 10,
            left: 14, // physical left, as in the approved layout
            child: Material(
              color: palette.card.withValues(alpha: 220 / 255),
              shape: CircleBorder(
                side: BorderSide(color: palette.goldHairline, width: 0.8),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onBack,
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(
                    Lu.arrowLeft,
                    color: palette.textPrimary,
                    size: 22,
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 22,
            bottom: 22,
            start: 80,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.end,
                  style: AdhkarStyles.title(palette),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    textAlign: TextAlign.end,
                    style: AdhkarStyles.subtitle(palette),
                  ),
                ],
                const SizedBox(height: 10),
                Container(
                  width: 120,
                  height: 1,
                  color: palette.gold.withValues(alpha: 170 / 255),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
