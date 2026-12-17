/// The reading screen's compact header: the collection's title and subtitle
/// over artwork (or a token-drawn ground), a back control at the physical
/// top-left, and a scrim so the type always reads.
library;

import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_geometry.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:khatwa/ui/widgets/design/lu_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The reading screen's header.
class AdhkarHeader extends StatelessWidget {
  /// Creates the header.
  const AdhkarHeader({
    required this.title,
    required this.subtitle,
    this.imageAsset,
    this.onBack,
    super.key,
  });

  /// The key a test finds the back control by.
  static const Key backKey = ValueKey<String>('adhkarHeaderBack');

  /// The collection's title.
  final String title;

  /// The collection's supporting line.
  final String subtitle;

  /// The collection's existing artwork, when one is chosen. `null` draws the
  /// token ground instead — never a copied or invented image.
  final String? imageAsset;

  /// Pops the reader.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    final statusBar = MediaQuery.paddingOf(context).top;
    final height = AdhkarGeometry.headerHeight + statusBar;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _ground(t),
          if (imageAsset != null)
            Image.asset(
              imageAsset!,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) => _ground(t),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  AdhkarColors.headerScrim(t).withValues(alpha: 0.55),
                  AdhkarColors.headerScrim(t).withValues(alpha: 0.92),
                ],
              ),
            ),
          ),
          Positioned(
            left: 10,
            top: statusBar + 8,
            child: _BackButton(onTap: onBack),
          ),
          Positioned(
            left: 18,
            right: 18,
            bottom: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AdhkarStyles.headerTitle(AdhkarColors.headerInk(t)),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AdhkarStyles.headerSubtitle(
                    AdhkarColors.headerMuted(t),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _ground(KhatwaTokens t) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topRight,
        end: Alignment.bottomLeft,
        colors: <Color>[
          AdhkarColors.headerScrim(t),
          AdhkarColors.headerScrim(t).withValues(alpha: 0.82),
          AdhkarColors.headerScrim(t),
        ],
      ),
    ),
  );
}

/// The round back control at the physical top-left.
class _BackButton extends StatelessWidget {
  const _BackButton({required this.onTap});

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return Material(
      color: AdhkarColors.headerScrim(t).withValues(alpha: 0.28),
      shape: const CircleBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: AdhkarHeader.backKey,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(9),
          child: Icon(Lu.arrowLeft, size: 20, color: AdhkarColors.headerInk(t)),
        ),
      ),
    );
  }
}
