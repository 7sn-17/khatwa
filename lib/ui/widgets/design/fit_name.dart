import 'package:material_ui/material_ui.dart';

/// A single name that must stay whole in a tight column.
///
/// It starts at the style's own size, then shrinks continuously until the
/// **entire** name fits on one line at a readable minimum. Only when that
/// minimum still cannot hold it in one line does it wrap onto two centred
/// lines (again shrinking to fit if needed). Ellipsis is reserved for a name
/// that is extreme even at two lines and the minimum size.
class KhatwaFitName extends StatelessWidget {
  /// Creates a fitted name.
  const KhatwaFitName(
    this.text, {
    required this.style,
    this.textAlign = TextAlign.center,
    this.minEffectiveFontSize = 10.0,
    this.maxLines = 2,
    super.key,
  });

  /// The full name.
  final String text;

  /// Base typography; its font size is the starting maximum.
  final TextStyle style;

  /// Horizontal alignment when it wraps.
  final TextAlign textAlign;

  /// The smallest rendered size (after the user's text scale) the name may
  /// shrink to before wrapping to [maxLines] and, only then, truncating.
  final double minEffectiveFontSize;

  /// The most lines an extreme name may take before ellipsis.
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final textScaler = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    // The real `Text` merges with the ambient DefaultTextStyle (which can
    // carry letterSpacing/height from the theme); measure the same style so
    // the fitted size and the painted size can never disagree.
    final inherited = DefaultTextStyle.of(context).style;
    final baseStyle = style.inherit ? inherited.merge(style) : style;
    final baseSize = baseStyle.fontSize ?? 14;
    final baseEffective = textScaler.scale(baseSize);
    final scale = baseEffective <= 0 ? 1.0 : baseEffective / baseSize;
    final minSize = (minEffectiveFontSize / scale).clamp(1.0, baseSize);
    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite) return _text(baseStyle, baseSize, maxLines);
        bool fitsAt(double size, int lines) {
          final painter = TextPainter(
            text: TextSpan(
              text: text,
              style: baseStyle.copyWith(fontSize: size),
            ),
            maxLines: lines,
            textDirection: direction,
            textScaler: textScaler,
            locale: locale,
            // Measure without an ellipsis so `didExceedMaxLines` tells the
            // truth about whether every letter fits.
          )..layout(maxWidth: maxWidth);
          return !painter.didExceedMaxLines;
        }

        double? largestFit(int lines) {
          if (fitsAt(baseSize, lines)) return baseSize;
          var size = baseSize;
          while (size > minSize + 0.01) {
            final next = (size - 0.25).clamp(minSize, baseSize);
            if (next >= size) break;
            size = next;
            if (fitsAt(size, lines)) return size;
          }
          return null;
        }

        final single = largestFit(1);
        if (single != null) return _text(baseStyle, single, 1);
        for (var lines = 2; lines <= maxLines; lines++) {
          final fit = largestFit(lines);
          if (fit != null) return _text(baseStyle, fit, lines);
        }
        return _text(baseStyle, minSize, maxLines);
      },
    );
  }

  Widget _text(TextStyle baseStyle, double size, int lines) => Text(
    text,
    textAlign: textAlign,
    maxLines: lines,
    softWrap: true,
    overflow: TextOverflow.ellipsis,
    style: baseStyle.copyWith(fontSize: size),
  );
}
