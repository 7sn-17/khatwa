import 'package:flutter/foundation.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:material_ui/material_ui.dart';

/// An ayah-level selection on one printed page.
///
/// The unit is the **ayah**, never a character: a page is drawn in glyph codes
/// that mean nothing outside their own page font, so the readable text is read
/// from the pack's plain `text` field and never from what is painted. That is
/// why a selection addresses whole ayahs and the handles snap to ayah
/// boundaries.
@immutable
class AyahSelection {
  /// Creates a selection from [locations] (ordered, distinct, on one page).
  const AyahSelection(this.locations);

  /// A selection of one ayah.
  AyahSelection.single(String location) : locations = <String>[location];

  /// The selected `surah:ayah` locations, in reading order.
  final List<String> locations;

  /// The first selected ayah.
  String get first => locations.first;

  /// The last selected ayah.
  String get last => locations.last;

  /// How many ayahs are selected.
  int get count => locations.length;

  /// Whether [location] is inside the selection.
  bool contains(String location) => locations.contains(location);

  /// The reference a member copies and shares: `اسم السورة ٢٥٥` or
  /// `اسم السورة ٢٥٥–٢٥٧`.
  ///
  /// [name] is the surah's Arabic name, resolved by the caller from the page's
  /// own data, so this never guesses.
  String reference(String Function(int surah) name) {
    if (locations.length == 1) {
      return '${name(_surahOf(first))} ${_ayahOf(first)}';
    }
    if (_surahOf(first) == _surahOf(last)) {
      return '${name(_surahOf(first))} ${_ayahOf(first)}–${_ayahOf(last)}';
    }
    return '${name(_surahOf(first))} ${_ayahOf(first)} - '
        '${name(_surahOf(last))} ${_ayahOf(last)}';
  }

  static int _surahOf(String location) => int.parse(location.split(':').first);

  static int _ayahOf(String location) => int.parse(location.split(':').last);

  @override
  bool operator ==(Object other) =>
      other is AyahSelection && listEquals(other.locations, locations);

  @override
  int get hashCode => Object.hashAll(locations);
}

/// One control on the floating bar.
@immutable
class AyahSelectionAction {
  /// Creates an action.
  const AyahSelectionAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.busy = false,
  });

  /// The Lucide glyph.
  final IconData icon;

  /// The Arabic label under the glyph.
  final String label;

  /// What the control does.
  final VoidCallback onTap;

  /// Whether the action is waiting on the server (the control goes dead).
  final bool busy;
}

/// The colours of the selection bar and its handles, per mode.
///
/// Cream with an emerald accent in light mode, deep green in dark — the bar is
/// an emphasis, never a second brand ground, and it is never the emerald in
/// light mode (owner, 2026-12-16).
@immutable
class SelectionPalette {
  /// Reads the palette for the app's brightness (legacy fallback).
  const SelectionPalette({required this.dark, this.theme});

  /// Derives the palette from the selected reader appearance so the bar
  /// harmonises with every paper/ink/accent combination.
  factory SelectionPalette.fromTheme(ReaderTheme theme) =>
      SelectionPalette(dark: theme.isDark, theme: theme);

  /// Whether the appearance is dark.
  final bool dark;

  /// The selected reader appearance, when available.
  final ReaderTheme? theme;

  Color _surface(ReaderTheme t) => t.isDark
      ? Color.lerp(t.bg.first, t.ink, 0.10)!
      : Color.lerp(t.bg.last, Colors.white, 0.66)!;

  /// The bar's ground: theme-tinted paper lift, never a second brand colour.
  Color get ground {
    final t = theme;
    if (t != null) return _surface(t);
    return dark ? const Color(0xFF16261F) : const Color(0xFFFFFDF6);
  }

  /// The bar's top stop for its subtle vertical glass gradient.
  Color get groundTop {
    final t = theme;
    if (t == null) return ground;
    final base = _surface(t);
    return t.isDark
        ? Color.lerp(base, t.ink, 0.035)!
        : Color.lerp(base, Colors.white, 0.35)!;
  }

  /// A hairline border derived from the appearance accent.
  Color get border {
    final t = theme;
    if (t == null) {
      return dark ? const Color(0x24FFFFFF) : const Color(0x1F14603F);
    }
    return t.accent.withValues(alpha: dark ? 0.34 : 0.24);
  }

  /// A soft shadow tinted by the appearance (never a heavy black slab).
  Color get shadow {
    final t = theme;
    if (t == null) {
      return dark ? const Color(0x66000000) : const Color(0x26000000);
    }
    return t.isDark
        ? const Color(0x66000000)
        : t.accent.withValues(alpha: 0.18);
  }

  /// The bar's text and glyphs.
  Color get ink =>
      theme?.ink ?? (dark ? const Color(0xFFF3EEE2) : const Color(0xFF14110B));

  /// The accent: the count, the reference and the handles.
  Color get accent =>
      theme?.accent ??
      (dark ? const Color(0xFF8FD3B4) : const Color(0xFF14603F));

  /// The wash painted under selected words.
  Color get wash {
    final t = theme;
    if (t == null) {
      return dark ? const Color(0x338FD3B4) : const Color(0x2E14603F);
    }
    return t.accent.withValues(alpha: dark ? 0.22 : 0.16);
  }

  /// The wash under the word (or ayah) being recited.
  ///
  /// Warm on purpose: the recitation's mark and the member's selection can be
  /// on the page at the same time, and two emerald washes would be one wash.
  Color get recitation =>
      dark ? const Color(0x33E8C46A) : const Color(0x33C08A2E);

  /// The rim around a handle, so it reads on any ground.
  Color get handleRim {
    final t = theme;
    if (t != null) return ground;
    return dark ? const Color(0xFF0B1513) : const Color(0xFFFFFDF6);
  }
}

/// The compact, rounded, soft-shadowed bar that floats over a selection.
class AyahSelectionBar extends StatelessWidget {
  /// Creates the bar.
  const AyahSelectionBar({
    required this.palette,
    required this.label,
    required this.reference,
    required this.actions,
    super.key,
  });

  /// The colours for the current mode (bar and handles agree).
  final SelectionPalette palette;

  /// The count of selected ayahs, e.g. «آية واحدة» or «٣ آيات».
  final String label;

  /// The reference, e.g. «البقرة ٢٥٥–٢٥٧».
  final String reference;

  /// The actions on the right of the label, in order.
  final List<AyahSelectionAction> actions;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[palette.groundTop, palette.ground],
        ),
        border: Border.all(color: palette.border, width: 1),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: palette.shadow,
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
          // A Wrap, not a Row: the count and actions sit on one line when
          // they fit and flow onto the next when they do not (narrow phone,
          // large font). The bar grows; no control is clipped or overflows.
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 2,
            runSpacing: 2,
            children: <Widget>[
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 132),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        height: 1.2,
                        color: palette.accent,
                      ),
                    ),
                    Text(
                      reference,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(
                        fontFamily: 'IBM Plex Sans Arabic',
                        fontSize: 11,
                        height: 1.2,
                        color: palette.ink.withValues(alpha: 0.72),
                      ),
                    ),
                  ],
                ),
              ),
              for (final action in actions)
                _BarAction(action: action, palette: palette),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarAction extends StatelessWidget {
  const _BarAction({required this.action, required this.palette});

  final AyahSelectionAction action;
  final SelectionPalette palette;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: action.busy ? null : action.onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              action.icon,
              size: 18,
              color: action.busy
                  ? palette.ink.withValues(alpha: 0.35)
                  : palette.ink,
            ),
            const SizedBox(height: 2),
            Text(
              action.label,
              maxLines: 1,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 10,
                height: 1.1,
                color: action.busy
                    ? palette.ink.withValues(alpha: 0.35)
                    : palette.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// One draggable end of a selection.
///
/// It is a plain filled circle with a rim — never a diamond or a square motif
/// (the owner's rule for this reader). It grows a little while it is dragged
/// and carries a soft shadow then, so the finger can see that it is holding
/// something and which of the two ends it has.
class AyahSelectionHandle extends StatelessWidget {
  /// Creates a handle.
  const AyahSelectionHandle({
    required this.palette,
    required this.dragging,
    required this.onDragStart,
    required this.onDragUpdate,
    required this.onDragEnd,
    super.key,
  });

  /// The colours for the current mode.
  final SelectionPalette palette;

  /// Whether this handle is the one being dragged.
  final bool dragging;

  /// A drag has begun on this handle.
  final VoidCallback onDragStart;

  /// The pointer moved to [Offset] in global coordinates.
  final ValueChanged<Offset> onDragUpdate;

  /// The drag is over.
  final VoidCallback onDragEnd;

  /// The handle's hit size (a finger, not a pixel).
  static const double hitSize = 40;

  /// The visible circle's diameter.
  static const double circleSize = 16;

  @override
  Widget build(BuildContext context) {
    final size = circleSize * (dragging ? 1.3 : 1);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (_) => onDragStart(),
      onPanUpdate: (details) => onDragUpdate(details.globalPosition),
      onPanEnd: (_) => onDragEnd(),
      onPanCancel: onDragEnd,
      child: SizedBox(
        width: hitSize,
        height: hitSize,
        child: Center(
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: palette.accent,
              shape: BoxShape.circle,
              border: Border.all(color: palette.handleRim, width: 1.8),
              boxShadow: dragging
                  ? const <BoxShadow>[
                      BoxShadow(
                        color: Color(0x59000000),
                        blurRadius: 8,
                        offset: Offset(0, 2),
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
