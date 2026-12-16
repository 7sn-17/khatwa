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
/// and the name is scaled down if a long name ever meets a narrow page, so the
/// cartouche is never overflowed.
class SurahHeaderBand extends StatelessWidget {
  /// Creates the band for [surah] (1..114).
  const SurahHeaderBand({required this.surah, required this.height, super.key});

  /// The surah whose name goes in the cartouche.
  final int surah;

  /// The printed line's height; the band fits inside it, never past it.
  final double height;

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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final name = surah >= 1 && surah <= names.length ? names[surah - 1] : '';
    // The name's ink follows the artwork: the dark band's cartouche is deep
    // green, so its name is the cream of the light band, never black on black.
    final ink = dark ? const Color(0xFFF6EDD6) : const Color(0xFF3B2F1A);
    return Center(
      child: SizedBox(
        height: height,
        child: AspectRatio(
          aspectRatio: artworkAspect,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final bandHeight = constraints.maxHeight;
              return Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  Image.asset(
                    assetFor(dark: dark),
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                    // The page is drawn at fit scale and only ever scales with
                    // the reader's own zoom, which does not re-raster the page.
                    gaplessPlayback: true,
                  ),
                  Align(
                    alignment: Alignment.center,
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
                            fontFamily: 'IBM Plex Sans Arabic',
                            fontSize: bandHeight * 0.5,
                            fontWeight: FontWeight.w600,
                            height: 1,
                            color: ink,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
