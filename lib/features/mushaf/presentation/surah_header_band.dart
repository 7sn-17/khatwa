import 'dart:math' as math;

import 'package:khatwa/features/mushaf/presentation/mushaf_names.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The approved surah band: the artwork, with the surah's name inside it.
///
/// The band is the owner's own image - `assets/images/surah_header_light.png`
/// and `surah_header_dark.png`, 819 x 92 - used exactly as approved: a slim
/// beige Madinah-style band in light mode, the deep-green and gold one at
/// night, with interlaced knots at both ends and one empty cartouche in the
/// middle. Nothing is drawn on top of it but the name, inside that cartouche,
/// in the app's own Arabic face.
///
/// The artwork is never stretched to a different shape — its aspect is fixed —
/// and it is never cropped either: the band takes the page's [sideInset] into
/// account, so a full page's line height (which would make it wider than the
/// screen) leaves it shorter instead of running under the screen's edges, and
/// the name is scaled down if a long name meets a narrow page, so the cartouche
/// is never overflowed.
class SurahHeaderBand extends StatelessWidget {
  /// Creates the band for [surah] (1..114).
  const SurahHeaderBand({
    required this.surah,
    required this.height,
    this.sideInset = 0,
    this.dark,
    super.key,
  });

  /// The surah whose name goes in the cartouche.
  final int surah;

  /// The printed line's height; the band fits inside it, never past it.
  final double height;

  /// The reader theme's darkness; null follows the app's own brightness.
  final bool? dark;

  /// The breathing space the band keeps from the page's edges, on both sides.
  ///
  /// The artwork's width follows its height, so without this the band at a full
  /// page's line height is wider than the phone and `BoxFit.cover` cropped it
  /// flat against both edges (owner's report, 2026-12-17).
  final double sideInset;

  /// The artwork's own aspect ratio (819 × 92).
  static const double artworkAspect = 819 / 92;

  /// Where the empty cartouche sits in the artwork, as fractions of its width.
  ///
  /// Measured on the approved file: the flat interior of the cartouche runs
  /// from 0.170 to 0.830 of the width, which is where the name belongs.
  static const double cartoucheLeft = 0.170;
  static const double cartoucheRight = 0.830;

  /// The artwork for the current mode.
  static String assetFor({required bool dark}) => dark
      ? 'assets/images/surah_header_dark.png'
      : 'assets/images/surah_header_light.png';

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final names = mushafSurahNames(l10n);
    final dark = this.dark ?? Theme.of(context).brightness == Brightness.dark;
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    // The name's ink follows the artwork: the dark band's cartouche is deep
    // green, so its name is the cream of the light band, never black on black.
    final ink = dark ? const Color(0xFFF6EDD6) : const Color(0xFF3B2F1A);
    return LayoutBuilder(
      builder: (context, constraints) {
        // The one size that keeps the artwork whole *and* inside the page: the
        // width that is left after the side inset, at the artwork's own aspect.
        final available = math.max<double>(
          1,
          constraints.maxWidth - sideInset * 2,
        );
        final bandHeight = math.min(height, available / artworkAspect);
        final bandWidth = bandHeight * artworkAspect;
        return Center(
          child: SizedBox(
            width: bandWidth,
            height: bandHeight,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                // `contain`, never `cover`: the box is already the
                // shape, so nothing is cropped and nothing is stretched.
                Image.asset(assetFor(dark: dark), fit: BoxFit.contain),
                Align(
                  child: FractionallySizedBox(
                    widthFactor: cartoucheRight - cartoucheLeft,
                    heightFactor: 0.62,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        name,
                        maxLines: 1,
                        softWrap: false,
                        textDirection: TextDirection.rtl,
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontFamily: kQuranicFace,
                          fontSize: bandHeight * 0.56,
                          fontWeight: FontWeight.w700,
                          height: 1,
                          color: ink,
                        ),
                      ),
                    ),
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
