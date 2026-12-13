import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// A group's look — its colour family and its icon — in one place.
///
/// The palette and the icon vocabulary were duplicated across three screens
/// (Create Group, Group Admin Settings, and the tile in `khatwa_widgets.dart`),
/// and they had already drifted: the pickers offered 24 icons while the tile
/// understood six, so two thirds of the choices rendered as the generic members
/// glyph. Nothing here may be duplicated again — a picker, a preview and the
/// tile all read *these* lists.
class GroupLook {
  GroupLook._();

  /// The cover palette: every colour family a group may wear.
  ///
  /// A stored `groups.cover` is an **index** into this list, so the list only
  /// ever grows (a shorter one would make a stored index point at another
  /// colour, i.e. silently repaint every existing group).
  static const List<(Color, Color)> covers = <(Color, Color)>[
    (Color(0xFF12705F), Color(0xFF0A3A33)),
    (Color(0xFFC08A2E), Color(0xFF8A5E14)),
    (Color(0xFF2F6FA3), Color(0xFF1D4D78)),
    (Color(0xFFB5651D), Color(0xFF7A4210)),
    (Color(0xFF7C5CBF), Color(0xFF4C3480)),
    (Color(0xFFC0455E), Color(0xFF7E2438)),
    (Color(0xFF2E8B6E), Color(0xFF14532D)),
    (Color(0xFF475569), Color(0xFF1E293B)),
    // Appended at the owner's request (2026-12-14) — never inserted: a stored
    // cover is an index into this list.
    (Color(0xFF0E7490), Color(0xFF155E75)),
    (Color(0xFFBE185D), Color(0xFF831843)),
    (Color(0xFF4D7C0F), Color(0xFF365314)),
    (Color(0xFF4338CA), Color(0xFF312E81)),
  ];

  /// The icon vocabulary, in the approved design's order.
  static const List<({String name, IconData icon})>
  icons = <({String name, IconData icon})>[
    (name: 'sunrise', icon: LucideIcons.sunrise),
    (name: 'moon', icon: LucideIcons.moon),
    (name: 'star', icon: LucideIcons.star),
    (name: 'flame', icon: LucideIcons.flame),
    (name: 'book-open', icon: LucideIcons.bookOpen),
    (name: 'users-round', icon: LucideIcons.usersRound),
    (name: 'house', icon: LucideIcons.house),
    (name: 'shield', icon: LucideIcons.shield),
    (name: 'crown', icon: LucideIcons.crown),
    (name: 'footprints', icon: LucideIcons.footprints),
    (name: 'bookmark', icon: LucideIcons.bookmark),
    (name: 'sun', icon: LucideIcons.sun),
    (name: 'globe', icon: LucideIcons.globe),
    (name: 'heart', icon: LucideIcons.heart),
    (name: 'leaf', icon: LucideIcons.leaf),
    (name: 'sprout', icon: LucideIcons.sprout),
    (name: 'waves', icon: LucideIcons.waves),
    (name: 'mountain', icon: LucideIcons.mountain),
    (name: 'feather', icon: LucideIcons.feather),
    (name: 'gem', icon: LucideIcons.gem),
    (name: 'compass', icon: LucideIcons.compass),
    (name: 'sparkles', icon: LucideIcons.sparkles),
    (name: 'flower', icon: LucideIcons.flower),
    (name: 'bird', icon: LucideIcons.bird),
    // A wider vocabulary for the group's face (owner, 2026-12-14). Names are
    // stored on `groups.icon_name`, whose only rule is `<= 40` characters, so
    // adding entries needs no migration — and `iconFor` still falls back to
    // the members glyph for anything it does not know.
    (name: 'trophy', icon: LucideIcons.trophy),
    (name: 'award', icon: LucideIcons.award),
    (name: 'target', icon: LucideIcons.target),
    (name: 'trending-up', icon: LucideIcons.trendingUp),
    (name: 'timer', icon: LucideIcons.timer),
    (name: 'pencil', icon: LucideIcons.pencil),
    (name: 'bell', icon: LucideIcons.bell),
    (name: 'gift', icon: LucideIcons.gift),
    (name: 'list', icon: LucideIcons.list),
    (name: 'hash', icon: LucideIcons.hash),
    (name: 'key', icon: LucideIcons.key),
    (name: 'lock', icon: LucideIcons.lock),
  ];

  /// The default icon a group wears before the member picks one.
  static const String defaultIcon = 'sunrise';

  /// The glyph for a stored `groups.icon_name`.
  ///
  /// An unknown name falls back to the members glyph rather than to nothing, so
  /// a tile always has a picture — and a name stored by an older build (or by a
  /// palette that has since been renamed) can never leave a blank square.
  static IconData iconFor(String name) {
    for (final entry in icons) {
      if (entry.name == name) return entry.icon;
    }
    // `book` was what the first build stored for the open-book glyph.
    if (name == 'book') return LucideIcons.bookOpen;
    return LucideIcons.users;
  }

  /// The name to store/display for a group: what it has, or a stable pick from
  /// its id so a group created before the look columns existed keeps one icon.
  static String iconNameFor(String? stored, String id) {
    if (stored != null && stored.isNotEmpty) return stored;
    return icons[stableHash(id) % icons.length].name;
  }

  /// The gradient pair for a group: its stored `cover` when it has one (clamped
  /// into the palette, so a value from a larger future palette cannot index
  /// past the end), and a value picked from its id otherwise.
  static (Color, Color) colorsFor(int? cover, String id) {
    if (cover == null) return covers[stableHash(id) % covers.length];
    return covers[cover.clamp(0, covers.length - 1)];
  }

  /// A **stable** hash of [value], for picking a look from an id.
  ///
  /// Deliberately not `String.hashCode`: Dart seeds that per process, so the
  /// same group id chose a different colour on every launch — which read as
  /// "the colour I picked is wrong". This FNV-1a is the same algorithm the
  /// local-reminder ids use, and for the same reason.
  static int stableHash(String value) {
    var hash = 0x811c9dc5;
    for (final unit in value.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash;
  }
}
