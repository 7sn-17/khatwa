import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The eight owner-created Adhkar artworks, one per slot.
///
/// A slot is a *position on the screen*, not a file: the hero's day and night
/// art are two slots that alternate, and a category's art is a slot the owner
/// can re-shoot without touching a screen.
enum AdhkarImageSlot {
  /// `ADHKAR_IMAGE_01` — hero by day: a sunrise mosque beside a lake, the
  /// mosque on the physical left.
  image01,

  /// `ADHKAR_IMAGE_02` — أذكار الصباح: a green valley at sunrise.
  image02,

  /// `ADHKAR_IMAGE_03` — أذكار المساء: a full moon over trees.
  image03,

  /// `ADHKAR_IMAGE_04` — أذكار الصلاة: a man seated in a mosque.
  image04,

  /// `ADHKAR_IMAGE_05` — أذكار النوم: a lantern beside a bed.
  image05,

  /// `ADHKAR_IMAGE_06` — الأدعية: open hands raised in supplication.
  image06,

  /// `ADHKAR_IMAGE_07` — أذكار متنوعة: sunlit leaves.
  image07,

  /// `ADHKAR_IMAGE_08` — hero by night: the same mosque under a full moon.
  image08;

  /// The slot's own debug identifier, `ADHKAR_IMAGE_01`…`08`.
  ///
  /// Shown only on the fallback surface and only in debug builds, so an
  /// unfilled slot is obvious while designing and invisible in release.
  String get label => 'ADHKAR_IMAGE_${(index + 1).toString().padLeft(2, '0')}';
}

/// The central slot → asset-path mapping — the one place an Adhkar artwork is
/// named.
///
/// A `null` entry means "this slot has no art yet", and
/// [AdhkarImageSlotView] then draws its fallback surface. Every slot is filled
/// today; the nullable shape is kept on purpose so emptying a slot stays a
/// one-line, non-crashing change.
const Map<AdhkarImageSlot, String?> kAdhkarImageAssets =
    <AdhkarImageSlot, String?>{
      AdhkarImageSlot.image01: 'assets/adhkar/adhkar_image_01.jpg',
      AdhkarImageSlot.image02: 'assets/adhkar/adhkar_image_02.jpg',
      AdhkarImageSlot.image03: 'assets/adhkar/adhkar_image_03.jpg',
      AdhkarImageSlot.image04: 'assets/adhkar/adhkar_image_04.jpg',
      AdhkarImageSlot.image05: 'assets/adhkar/adhkar_image_05.jpg',
      AdhkarImageSlot.image06: 'assets/adhkar/adhkar_image_06.jpg',
      AdhkarImageSlot.image07: 'assets/adhkar/adhkar_image_07.jpg',
      AdhkarImageSlot.image08: 'assets/adhkar/adhkar_image_08.jpg',
    };

/// Draws one [AdhkarImageSlot], cropped to `cover` and pinned by `alignment`.
///
/// The crop is **physical** on purpose: the artwork does not mirror in RTL, and
/// every one of the owner's photos puts its subject on the physical left, so a
/// plain [Alignment] is what keeps the mosque, the moon or the hands visible
/// while the near-square card crops the picture's sides.
///
/// Decoding is bounded. `cover` scales by whichever axis is tighter: a wide
/// slot (the hero) is bounded by its **width**, a near-square one (a card) by
/// its **height**, and the caller passes exactly that one as [cacheWidth] or
/// [cacheHeight]. Nothing is ever decoded at full size, and nothing is
/// upscaled.
///
/// It never throws: a slot with no asset, and an asset that cannot be decoded,
/// both fall back to a restrained surface drawn from theme tokens.
class AdhkarImageSlotView extends StatelessWidget {
  /// Creates a slot view.
  const AdhkarImageSlotView({
    required this.slot,
    required this.alignment,
    this.cacheWidth,
    this.cacheHeight,
    super.key,
  });

  /// Which artwork to draw.
  final AdhkarImageSlot slot;

  /// Where the `cover` crop is pinned inside the slot.
  final AlignmentGeometry alignment;

  /// Decode width in physical pixels, when the slot is width-bound.
  final int? cacheWidth;

  /// Decode height in physical pixels, when the slot is height-bound.
  final int? cacheHeight;

  @override
  Widget build(BuildContext context) {
    final path = kAdhkarImageAssets[slot];
    if (path == null) return _AdhkarImageFallback(slot: slot);
    return Image.asset(
      path,
      fit: BoxFit.cover,
      alignment: alignment,
      cacheWidth: cacheWidth,
      cacheHeight: cacheHeight,
      excludeFromSemantics: true,
      errorBuilder: (context, error, stack) => _AdhkarImageFallback(slot: slot),
    );
  }
}

/// What an unfilled or undecodable slot shows: a soft emerald wash, plus the
/// slot's own name **in debug builds only**.
///
/// Drawn entirely from [KhatwaTokens] so it is correct in light and dark, and
/// wrapped in `SizedBox.expand` in release so the surface is real but silent —
/// never a fake picture, never a crash.
class _AdhkarImageFallback extends StatelessWidget {
  const _AdhkarImageFallback({required this.slot});

  final AdhkarImageSlot slot;

  @override
  Widget build(BuildContext context) {
    final t = KhatwaTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: <Color>[t.card2, t.card],
        ),
      ),
      child: kDebugMode
          ? Center(
              child: Text(
                slot.label,
                style: TextStyle(fontSize: 11, color: t.muted),
              ),
            )
          : const SizedBox.expand(),
    );
  }
}
