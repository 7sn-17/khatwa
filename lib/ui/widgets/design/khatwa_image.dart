import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:khatwa/core/media/image_cache.dart';
import 'package:khatwa/core/media/image_urls.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// A remote image with the app's disk cache in front of it.
///
/// The first load downloads once and is kept for a year, so every later open
/// shows the picture immediately — no waiting, no flicker. While it loads (only
/// the very first time) the optional [placeholder] shows; on failure the
/// [errorWidget] does.
class KhatwaImage extends StatelessWidget {
  /// Creates a cached image.
  const KhatwaImage({
    required this.url,
    required this.fit,
    this.width,
    this.height,
    this.radius,
    this.memCacheWidth,
    this.placeholder,
    this.errorWidget,
    super.key,
  });

  /// The (already transformed) image URL.
  final String url;

  /// How to fit the image.
  final BoxFit fit;

  /// Rendered width.
  final double? width;

  /// Rendered height.
  final double? height;

  /// Optional rounded clip.
  final BorderRadius? radius;

  /// Decode width in physical pixels, to keep memory small.
  final int? memCacheWidth;

  /// Shown while the first download runs.
  final Widget? placeholder;

  /// Shown when the image cannot be loaded.
  final Widget? errorWidget;

  @override
  Widget build(BuildContext context) {
    final image = CachedNetworkImage(
      imageUrl: url,
      cacheKey: url,
      cacheManager: KhatwaImageCache.instance,
      fit: fit,
      width: width,
      height: height,
      memCacheWidth: memCacheWidth,
      fadeInDuration: const Duration(milliseconds: 200),
      fadeOutDuration: Duration.zero,
      placeholder: (context, _) => placeholder ?? const _SoftBox(),
      errorWidget: (context, _, error) => errorWidget ?? const _SoftBox(),
    );
    final clip = radius;
    if (clip == null) return image;
    return ClipRRect(borderRadius: clip, child: image);
  }
}

/// An avatar that shows the member's photo when there is one, and their
/// initial on a colour otherwise. The photo fades in over the initial, so the
/// avatar is never empty.
class KhatwaAvatar extends StatelessWidget {
  /// Creates an avatar.
  const KhatwaAvatar({
    required this.name,
    required this.backgroundColor,
    this.size = 44,
    this.imageUrl,
    this.border,
    this.foregroundColor,
    super.key,
  });

  /// Display name (its first letter is the fallback).
  final String name;

  /// Fallback background colour.
  final Color backgroundColor;

  /// Diameter.
  final double size;

  /// Stored image URL, if any.
  final String? imageUrl;

  /// Optional ring.
  final BoxBorder? border;

  /// Colour of the fallback letter. Defaults to white; a bright seed colour
  /// (the dark-mode emerald) needs a dark letter to stay readable.
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) {
    final target = ImageUrls.avatar(imageUrl);
    final letter = name.trim().isEmpty
        ? '؟'
        : String.fromCharCode(name.trim().runes.first);
    // The avatar is a **circle of a fixed size**, whichever parent it lands in.
    // A `Container` with a width under a `CrossAxisAlignment.stretch` column is
    // forced to the full width while its height stays `size` — the circle
    // becomes a wide oval and `BoxFit.cover` then zooms the photo into it,
    // which is why a member's picture looked "very close and cropped" in the
    // profile sheet but normal in the list. `Align` with a factor of 1 keeps
    // its own size under loose constraints and centres the fixed circle under
    // tight ones, so no caller has to remember this.
    return Align(
      alignment: Alignment.center,
      widthFactor: 1,
      heightFactor: 1,
      child: Container(
        width: size.w,
        height: size.w,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: backgroundColor,
          shape: BoxShape.circle,
          border: border,
        ),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Center(
              child: Text(
                letter,
                style: TextStyle(
                  fontSize: size.w * 0.43,
                  fontWeight: FontWeight.w700,
                  color: foregroundColor ?? Colors.white,
                  height: 1,
                ),
              ),
            ),
            if (target != null)
              ClipOval(
                child: KhatwaImage(
                  url: target,
                  fit: BoxFit.cover,
                  memCacheWidth: (size.w * 3).round(),
                  placeholder: const SizedBox.shrink(),
                  errorWidget: const SizedBox.shrink(),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Warms the cache before the image is on screen (used for the signed-in
/// user's avatar at startup, so اليوم opens with the photo already there).
class KhatwaImageWarmup {
  KhatwaImageWarmup._();

  /// Downloads (or reads from disk) the avatar for [url].
  static Future<void> avatar(BuildContext context, String? url) async {
    final target = ImageUrls.avatar(url);
    if (target == null) return;
    try {
      await precacheImage(
        CachedNetworkImageProvider(
          target,
          cacheManager: KhatwaImageCache.instance,
        ),
        context,
      );
    } on Object {
      // Warming is best effort — never block a screen for it.
    }
  }
}

class _SoftBox extends StatelessWidget {
  const _SoftBox();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(color: KhatwaTokens.of(context).soft);
  }
}
