import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:khatwa/core/share/qr_code.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// The colours of one shared QR badge.
///
/// The gradient, quiet tile, border and icon ring are all parameters so the
/// badge can always be re-coloured from the app palette without touching its
/// geometry or scannability. [khatwa] is the default: the app's deep emerald
/// to emerald gradient on a white quiet tile, with a gold ring.
class ShareQrPalette {
  /// Creates a palette.
  const ShareQrPalette({
    required this.background,
    required this.gradientStart,
    required this.gradientMid,
    required this.gradientEnd,
    required this.nameColor,
    required this.borderColor,
    required this.iconRing,
  });

  /// Quiet tile behind the code and the centre medallion.
  final Color background;

  /// Gradient start (top-left).
  final Color gradientStart;

  /// Gradient middle.
  final Color gradientMid;

  /// Gradient end (bottom-right).
  final Color gradientEnd;

  /// App-name ink under the icon.
  final Color nameColor;

  /// Hairline around the rounded tile and centre clearing.
  final Color borderColor;

  /// Ring around the centred app icon.
  final Color iconRing;

  /// The default Khatwa palette, derived from the production tokens only.
  static final ShareQrPalette khatwa = ShareQrPalette(
    background: KhatwaColors.lightCard,
    gradientStart: KhatwaColors.heroDeep,
    gradientMid: KhatwaColors.emerald,
    gradientEnd: Color.lerp(
      KhatwaColors.emerald,
      KhatwaColors.successBright,
      0.24,
    )!,
    nameColor: KhatwaColors.heroDeep,
    borderColor: KhatwaColors.gold.withValues(alpha: 0.38),
    iconRing: KhatwaColors.gold,
  );
}

/// The measured geometry of one square QR badge.
class ShareQrGeometry {
  const ShareQrGeometry._({
    required this.badgeRect,
    required this.moduleSize,
    required this.qrRect,
    required this.clearingRect,
  });

  /// Measures [badgeRect] using the QR quiet zone (four modules on each side).
  factory ShareQrGeometry.of(Rect badgeRect) {
    const modules = 33;
    const quietModules = 4;
    const totalModules = modules + quietModules * 2;
    final module = badgeRect.width / totalModules;
    final qrRect = Rect.fromLTWH(
      badgeRect.left + quietModules * module,
      badgeRect.top + quietModules * module,
      modules * module,
      modules * module,
    );
    // 13×13 modules in the middle, centred on the code: enough room for the
    // app icon and its name while keeping finders, timing and alignment clear.
    final clearingRect = Rect.fromLTWH(
      qrRect.left + 10 * module,
      qrRect.top + 10 * module,
      13 * module,
      13 * module,
    );
    return ShareQrGeometry._(
      badgeRect: badgeRect,
      moduleSize: module,
      qrRect: qrRect,
      clearingRect: clearingRect,
    );
  }

  /// Full square badge including the quiet zone.
  final Rect badgeRect;

  /// Side length of one QR module in canvas pixels.
  final double moduleSize;

  /// The 33×33 module area (inside the quiet zone).
  final Rect qrRect;

  /// The rounded centre clearing that holds the icon and app name.
  final Rect clearingRect;
}

/// The measured centre layout shared by the painter and the widget.
class ShareQrCenterLayout {
  const ShareQrCenterLayout._({
    required this.iconRect,
    required this.namePainter,
    required this.nameOffset,
  });

  /// The square icon rect, centred above the name.
  final Rect iconRect;

  /// The fitted app-name painter.
  final TextPainter namePainter;

  /// Top-left where [namePainter] is painted.
  final Offset nameOffset;
}

ShareQrCenterLayout _centerLayout(
  Rect clearing,
  String appName,
  ShareQrPalette palette,
) {
  final maxTextWidth = clearing.width * 0.82;
  var fontSize = clearing.width * 0.21;
  TextPainter measure(double size) => TextPainter(
    text: TextSpan(
      text: appName,
      style: TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontSize: size,
        fontWeight: FontWeight.w800,
        height: 1.15,
        color: palette.nameColor,
      ),
    ),
    textDirection: TextDirection.rtl,
    textAlign: TextAlign.center,
    maxLines: 1,
  )..layout();

  var name = measure(fontSize);
  if (name.width > maxTextWidth && name.width > 0) {
    fontSize *= maxTextWidth / name.width;
    name = measure(fontSize);
  }
  final iconSize = clearing.width * 0.50;
  final gap = clearing.width * 0.055;
  final total = iconSize + gap + name.height;
  final top = clearing.top + (clearing.height - total) / 2;
  final iconRect = Rect.fromCenter(
    center: Offset(clearing.center.dx, top + iconSize / 2),
    width: iconSize,
    height: iconSize,
  );
  return ShareQrCenterLayout._(
    iconRect: iconRect,
    namePainter: name,
    nameOffset: Offset(
      clearing.center.dx - name.width / 2,
      top + iconSize + gap,
    ),
  );
}

/// Paints one complete Khatwa QR badge into [rect].
///
/// The QR itself is the pure-Dart [kKhatwaShareQr] matrix (version 4-H, URL
/// `https://7sn-17.github.io`). Modules are drawn as rounded connected blobs
/// with a gradient from the app palette; the three finders keep the QR's
/// rounded-square ring and centre dot; the middle clearing carries the app
/// icon above the app name. The quiet zone is always at least four modules.
void paintShareQrBadge(
  Canvas canvas, {
  required Rect rect,
  required String appName,
  ShareQrPalette? palette,
  ui.Image? appIcon,
  bool drawIcon = true,
  bool drawName = true,
}) {
  final colors = palette ?? ShareQrPalette.khatwa;
  final geometry = ShareQrGeometry.of(rect);
  final module = geometry.moduleSize;
  final qr = kKhatwaShareQr;
  final qrRect = geometry.qrRect;

  // Quiet rounded tile with a hairline border.
  final tile = RRect.fromRectAndRadius(
    rect,
    Radius.circular(rect.width * 0.11),
  );
  canvas
    ..drawRRect(tile, Paint()..color = colors.background)
    ..drawRRect(
      tile,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max<double>(1, rect.width * 0.006)
        ..color = colors.borderColor,
    );

  final gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: <Color>[
      colors.gradientStart,
      colors.gradientMid,
      colors.gradientEnd,
    ],
    stops: const <double>[0, 0.52, 1],
  ).createShader(qrRect);
  final fill = Paint()
    ..shader = gradient
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  final stroke = Paint()
    ..shader = gradient
    ..style = PaintingStyle.stroke
    ..strokeWidth = module * 0.92
    ..strokeCap = StrokeCap.round
    ..isAntiAlias = true;

  // Finder patterns: rounded outer ring, quiet inner ring, centre dot.
  for (final origin in <Offset>[
    Offset.zero,
    Offset((qr.size - 7).toDouble(), 0),
    Offset(0, (qr.size - 7).toDouble()),
  ]) {
    final outer = Rect.fromLTWH(
      qrRect.left + origin.dx * module,
      qrRect.top + origin.dy * module,
      module * 7,
      module * 7,
    );
    final inner = outer.deflate(module);
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(outer, Radius.circular(module * 2)),
        fill,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(inner, Radius.circular(module * 1.35)),
        Paint()..color = colors.background,
      )
      ..drawCircle(outer.center, module * 1.5, fill);
  }

  bool inFinder(int x, int y) {
    final last = qr.size - 7;
    return (x < 7 && y < 7) || (x >= last && y < 7) || (x < 7 && y >= last);
  }

  // Rounded modules: one dot per dark module plus rounded bridges to its
  // orthogonal dark neighbours, so runs merge into smooth capsules and
  // isolated modules stay clean dots.
  for (var y = 0; y < qr.size; y++) {
    for (var x = 0; x < qr.size; x++) {
      if (!qr.isDark(x, y) || inFinder(x, y)) continue;
      final center = Offset(
        qrRect.left + (x + 0.5) * module,
        qrRect.top + (y + 0.5) * module,
      );
      canvas.drawCircle(center, module * 0.46, fill);
      if (x + 1 < qr.size && qr.isDark(x + 1, y) && !inFinder(x + 1, y)) {
        canvas.drawLine(center, center + Offset(module, 0), stroke);
      }
      if (y + 1 < qr.size && qr.isDark(x, y + 1) && !inFinder(x, y + 1)) {
        canvas.drawLine(center, center + Offset(0, module), stroke);
      }
    }
  }

  // Centre clearing: clean quiet patch for the app icon and name.
  final clearing = geometry.clearingRect;
  final clearingRRect = RRect.fromRectAndRadius(
    clearing,
    Radius.circular(clearing.width * 0.26),
  );
  canvas
    ..drawRRect(clearingRRect, Paint()..color = colors.background)
    ..drawRRect(
      clearingRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max<double>(1, module * 0.07)
        ..color = colors.borderColor,
    );

  final center = _centerLayout(clearing, appName, colors);
  if (drawIcon) {
    final iconRect = center.iconRect;
    final iconRadius = Radius.circular(iconRect.width * 0.28);
    final iconRRect = RRect.fromRectAndRadius(iconRect, iconRadius);
    if (appIcon != null) {
      canvas
        ..save()
        ..clipRRect(iconRRect)
        ..drawImageRect(
          appIcon,
          Rect.fromLTWH(
            0,
            0,
            appIcon.width.toDouble(),
            appIcon.height.toDouble(),
          ),
          iconRect,
          Paint()..filterQuality = FilterQuality.high,
        )
        ..restore();
    }
    canvas.drawRRect(
      iconRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max<double>(1.2, iconRect.width * 0.04)
        ..color = colors.iconRing,
    );
  }
  if (drawName) {
    center.namePainter.paint(canvas, center.nameOffset);
  }
}

/// A widget wrapper for [paintShareQrBadge] used inside Flutter artwork (the
/// khatmah certificate). The app icon is painted as an asset overlay so the
/// artwork stays crisp and never needs a network or plugin.
class ShareQrBadge extends StatelessWidget {
  /// Creates a QR badge of [size] logical pixels.
  const ShareQrBadge({
    required this.size,
    required this.appName,
    this.palette,
    super.key,
  });

  /// Square size in logical pixels.
  final double size;

  /// The app name shown under the centred icon.
  final String appName;

  /// Optional colour override; defaults to [ShareQrPalette.khatwa].
  final ShareQrPalette? palette;

  @override
  Widget build(BuildContext context) {
    final colors = palette ?? ShareQrPalette.khatwa;
    final geometry = ShareQrGeometry.of(Rect.fromLTWH(0, 0, size, size));
    final center = _centerLayout(geometry.clearingRect, appName, colors);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(
              painter: _ShareQrPainter(appName: appName, palette: colors),
            ),
          ),
          Positioned.fromRect(
            rect: center.iconRect,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(
                  center.iconRect.width * 0.28,
                ),
                border: Border.all(
                  color: colors.iconRing,
                  width: math.max<double>(1.2, center.iconRect.width * 0.04),
                ),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(
                  center.iconRect.width * 0.28,
                ),
                child: Image.asset(
                  'assets/icon/app_icon.png',
                  fit: BoxFit.cover,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareQrPainter extends CustomPainter {
  const _ShareQrPainter({required this.appName, required this.palette});

  final String appName;
  final ShareQrPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    paintShareQrBadge(
      canvas,
      rect: Offset.zero & size,
      appName: appName,
      palette: palette,
      drawIcon: false,
    );
  }

  @override
  bool shouldRepaint(covariant _ShareQrPainter oldDelegate) =>
      oldDelegate.appName != appName || oldDelegate.palette != palette;
}
