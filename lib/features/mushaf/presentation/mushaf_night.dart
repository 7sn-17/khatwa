import 'package:material_ui/material_ui.dart';

/// The colour filter that turns a printed page into a night page.
///
/// The reader and the tab's thumbnails both go through it, so a dark-mode grid
/// and a dark-mode page look alike. It is applied at paint time only — the
/// cached PNG is never modified or re-saved, which is why switching back to
/// light restores the page pixel for pixel.
///
/// **Deliberately not a plain inversion.** Inverting each channel on its own
/// turns the printed ornamental border — green and gold — into **pink**, which
/// clashed with the app's theme. This matrix *desaturates first*, keeps a trace
/// of the original hue so the page stays warm instead of flat grey, then
/// inverts, then dims by 10% so a night page is never a bright rectangle in a
/// dark app:
///
///     out = (1 - (0.15 · colour + 0.85 · luma)) · 0.9
///
/// The numbers below are that expression expanded per output channel (Rec. 601
/// luma weights); the constant term carries both the inversion and the dim
/// (`255 · 0.9 ≈ 230`). Coefficients are negative because the inversion flips
/// the sign.
const ColorFilter kMushafNightFilter = ColorFilter.matrix(<double>[
  -0.364, -0.449, -0.087, 0, 230, //
  -0.229, -0.584, -0.087, 0, 230, //
  -0.229, -0.449, -0.222, 0, 230, //
  0, 0, 0, 1, 0, //
]);
