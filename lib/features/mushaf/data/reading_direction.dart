import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// How the reader moves on to the next page.
///
/// A device-local display preference (Settings → القراءة → اتجاه التمرير). It
/// changes paging direction only: never the page order, the zoom, the layout of
/// the Mushaf tab, or the printed page itself.
enum ReadingDirection {
  /// Pages follow one below another; swipe up to continue.
  down('down', LucideIcons.arrowDown),

  /// The natural Arabic mushaf page turn: swipe right for the next page.
  right('right', LucideIcons.arrowRight),

  /// Swipe left for the next page.
  left('left', LucideIcons.arrowLeft);

  const ReadingDirection(this.storageKey, this.icon);

  /// The value persisted in shared preferences.
  final String storageKey;

  /// The icon drawn beside the option.
  final IconData icon;

  /// The default — the natural Arabic mushaf page turn.
  static const ReadingDirection fallback = ReadingDirection.right;

  /// [value] as stored in preferences, falling back to [fallback] when it is
  /// missing or unrecognised.
  static ReadingDirection fromStorage(String? value) {
    for (final direction in values) {
      if (direction.storageKey == value) return direction;
    }
    return fallback;
  }

  /// Whether paging runs vertically.
  bool get isVertical => this == ReadingDirection.down;

  /// Whether the horizontal pager is drawn reversed, so that a swipe to the
  /// **right** advances to the next page.
  bool get reversed => this == ReadingDirection.right;
}
