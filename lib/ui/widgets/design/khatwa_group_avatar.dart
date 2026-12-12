import 'package:khatwa/core/media/image_urls.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/ui/models/group_look.dart';
import 'package:khatwa/ui/widgets/design/khatwa_image.dart';
import 'package:material_ui/material_ui.dart';

/// The one square a group is drawn with: its uploaded picture when it has one,
/// and its own gradient plus icon otherwise.
///
/// Every screen that shows a group uses this — the Today chooser, the discovery
/// cards, the group screen, Group Admin Settings, Create Group and the
/// app-admin list. They each used to build their own container, which is how
/// the same group ended up with three different looks. There is no other
/// group tile.
class KhatwaGroupAvatar extends StatelessWidget {
  /// Creates a group tile.
  const KhatwaGroupAvatar({
    required this.colors,
    required this.icon,
    super.key,
    this.pictureUrl,
    this.size = 34,
    this.radius = 11,
    this.iconSize,
    this.border,
    this.busy = false,
    this.badge,
  });

  /// The gradient stops, from [GroupLook.colorsFor].
  final (Color, Color) colors;

  /// The glyph for the stored icon name, from [GroupLook.iconFor].
  final IconData icon;

  /// The uploaded picture, when the read behind this tile carries one. It wins
  /// over the gradient whenever it is present.
  final String? pictureUrl;

  /// Square side, in logical pixels — each call site keeps its own geometry.
  final double size;

  /// Corner radius.
  final double radius;

  /// Glyph size; defaults to two thirds of [size].
  final double? iconSize;

  /// An optional outline drawn over the whole square (the group header's tile
  /// wears a light one).
  final BoxBorder? border;

  /// Replaces the picture/glyph with a spinner scrim — used while a fresh
  /// picture is uploading.
  final bool busy;

  /// An optional corner badge (the Create Group screen's camera button).
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Exactly what the member avatar asks for — one square, at 3× the drawn
    // size — so a group picture and a profile photo are cropped and scaled the
    // same way. (It used to ask for the wide cover transform and then crop it
    // to a square here, which zoomed the photo to its middle half.)
    final photo = busy ? null : ImageUrls.tile(pictureUrl);
    final radiusValue = BorderRadius.circular(radius);
    final tile = SizedBox(
      width: size,
      height: size,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: photo == null
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[colors.$1, colors.$2],
                    )
                  : null,
              // The photo sits on the card's own soft tone while it loads,
              // never on nothing: a tile can never flash a dark square.
              color: photo == null
                  ? null
                  : (isDark ? KhatwaColors.darkSoft : KhatwaColors.lightSoft),
              borderRadius: radiusValue,
            ),
          ),
          if (photo == null)
            Center(
              child: Icon(
                icon,
                size: iconSize ?? size * 0.66,
                color: Colors.white,
              ),
            )
          else
            KhatwaImage(
              url: photo,
              fit: BoxFit.cover,
              memCacheWidth: (size * 3).round(),
              placeholder: const SizedBox.shrink(),
              errorWidget: const SizedBox.shrink(),
            ),
          if (busy)
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0x66000000),
                borderRadius: radiusValue,
              ),
              child: const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    final clipped = ClipRRect(borderRadius: radiusValue, child: tile);
    final withBorder = border == null
        ? clipped
        : DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radiusValue,
              border: border,
            ),
            child: clipped,
          );
    if (badge == null) return withBorder;
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[withBorder, badge!],
    );
  }
}
