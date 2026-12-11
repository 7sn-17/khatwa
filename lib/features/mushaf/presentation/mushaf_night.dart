import 'package:material_ui/material_ui.dart';

/// The colour filter that turns a printed page into a night page: the very same
/// pixels, inverted.
///
/// The reader and the tab's thumbnails both go through it, so a dark-mode grid
/// and a dark-mode page look alike. It is applied at paint time only — the
/// cached PNG is never modified or re-saved, which is why switching back to
/// light restores the page pixel for pixel.
const ColorFilter kMushafNightFilter = ColorFilter.matrix(<double>[
  -1,
  0,
  0,
  0,
  255,
  0,
  -1,
  0,
  0,
  255,
  0,
  0,
  -1,
  0,
  255,
  0,
  0,
  0,
  1,
  0,
]);
