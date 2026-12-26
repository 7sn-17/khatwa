import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Compact header. Title/subtitle are real text; artwork is a swappable image.
///
/// A null [imageAsset] draws the pure-Dart Khatwa gradient instead (used by
/// the supplication doors, which have no photograph of their own).
class AdhkarHeader extends StatelessWidget {
  const AdhkarHeader({
    super.key,
    required this.title,
    required this.palette,
    this.subtitle,
    this.imageAsset = 'assets/adhkar/adhkar_image_01.jpg',
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final String? imageAsset;
  final AdhkarPalette palette;
  final VoidCallback? onBack;

  static const double height = 190;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.of(context).padding.top;
    final cacheWidth =
        (MediaQuery.sizeOf(context).width *
                MediaQuery.devicePixelRatioOf(context))
            .round();
    final image = imageAsset;
    final tokens = KhatwaTokens.of(context);
    return SizedBox(
      height: height + top,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (image != null) ...<Widget>[
            Image.asset(
              image,
              fit: BoxFit.cover,
              cacheWidth: cacheWidth,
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
          ] else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: <Color>[
                    tokens.hero,
                    Color.alphaBlend(
                      tokens.pri.withValues(alpha: 0.55),
                      tokens.hero,
                    ),
                  ],
                ),
              ),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const AlignmentDirectional(0.75, -0.85),
                    radius: 1.15,
                    colors: <Color>[
                      tokens.gold.withValues(alpha: 0.20),
                      tokens.gold.withValues(alpha: 0),
                    ],
                  ),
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
              ],
            ),
          ),
        ],
      ),
    );
  }
}
