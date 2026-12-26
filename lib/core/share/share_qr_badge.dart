import 'dart:ui' as ui;

import 'package:khatwa/core/share/qr_code.dart';
import 'package:material_ui/material_ui.dart';

/// The colours of one shared QR badge.
///
/// [khatwa] is the light palette: a pure white ground, black finders and the
/// dark-mode emerald fading into deep emerald for scannability. [dark] is the
/// night palette: a deep pine ground, pale finders and a vivid
/// emerald-to-mint gradient. Both share the same geometry and scannability.
class ShareQrPalette {
  /// Creates a palette.
  const ShareQrPalette({
    required this.background,
    required this.finder,
    required this.gradientStart,
    required this.gradientMid,
    required this.gradientEnd,
  });

  /// Full square ground behind the code and centre mark.
  final Color background;

  /// Solid colour of the three rounded finder patterns.
  final Color finder;

  /// Gradient start at the top of the code.
  final Color gradientStart;

  /// Gradient middle.
  final Color gradientMid;

  /// Gradient end at the bottom of the code.
  final Color gradientEnd;

  /// The default light Khatwa palette.
  static const ShareQrPalette khatwa = ShareQrPalette(
    background: Color(0xFFFFFFFF),
    finder: Color(0xFF000000),
    gradientStart: Color(0xFF19B88D),
    gradientMid: Color(0xFF15A97C),
    gradientEnd: Color(0xFF0B5E45),
  );

  /// The dark palette: deep pine with luminous emerald-to-mint blocks.
  static const ShareQrPalette dark = ShareQrPalette(
    background: Color(0xFF051B16),
    finder: Color(0xFFF4FFF9),
    gradientStart: Color(0xFF19B88D),
    gradientMid: Color(0xFF63E7C4),
    gradientEnd: Color(0xFFD3FFF1),
  );

  /// The matching palette for [brightness].
  static ShareQrPalette of(Brightness brightness) =>
      brightness == Brightness.dark ? dark : khatwa;
}

/// The measured geometry of one square QR badge.
class ShareQrGeometry {
  const ShareQrGeometry._({
    required this.badgeRect,
    required this.moduleSize,
    required this.qrRect,
    required this.clearingRect,
  });

  /// Measures [badgeRect] using the two-module quiet zone and the compact
  /// central clearing.
  factory ShareQrGeometry.of(Rect badgeRect) {
    const modules = 29;
    const quietModules = 2;
    const totalModules = modules + quietModules * 2;
    final module = badgeRect.width / totalModules;
    final qrRect = Rect.fromLTWH(
      badgeRect.left + quietModules * module,
      badgeRect.top + quietModules * module,
      modules * module,
      modules * module,
    );
    const clearingModules = 7;
    const clearingStart = (modules - clearingModules) ~/ 2;
    final clearingRect = Rect.fromLTWH(
      qrRect.left + clearingStart * module,
      qrRect.top + clearingStart * module,
      clearingModules * module,
      clearingModules * module,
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

  /// The 29×29 module area inside the quiet zone.
  final Rect qrRect;

  /// The compact rounded centre clearing that holds the large app icon.
  final Rect clearingRect;
}

const double _iconScale = 0.96;
const double _iconCornerFraction = 0.26;
const double _clearingCornerFraction = 0.30;

Rect _iconRect(Rect clearing) => Rect.fromCenter(
  center: clearing.center,
  width: clearing.width * _iconScale,
  height: clearing.width * _iconScale,
);

/// Paints one complete Khatwa QR badge into [rect].
///
/// The QR itself is the pure-Dart [kKhatwaShareQr] matrix (version 3-H, 29×29,
/// URL `https://7sn-17.github.io`). Modules are clean square blocks filled with
/// a vertical emerald gradient; the three finders use the palette's solid
/// finder colour; the compact 7×7 clearing blends into the ground and carries
/// the large centred app icon. There is no border, frame, wave or app name.
void paintShareQrBadge(
  Canvas canvas, {
  required Rect rect,
  ShareQrPalette? palette,
  ui.Image? appIcon,
  bool drawIcon = true,
}) {
  final colors = palette ?? ShareQrPalette.khatwa;
  final geometry = ShareQrGeometry.of(rect);
  final module = geometry.moduleSize;
  final qr = kKhatwaShareQr;
  final qrRect = geometry.qrRect;

  // Full-bleed square ground: no rounded tile edge and no border.
  canvas.drawRect(rect, Paint()..color = colors.background);

  final gradient = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: <Color>[
      colors.gradientStart,
      colors.gradientMid,
      colors.gradientEnd,
    ],
    stops: const <double>[0, 0.55, 1],
  ).createShader(qrRect);
  final blockPaint = Paint()
    ..shader = gradient
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;

  bool inFinder(int x, int y) {
    final last = qr.size - 7;
    return (x < 7 && y < 7) || (x >= last && y < 7) || (x < 7 && y >= last);
  }

  // Clean square blocks, slightly overlapped so connected runs read as one
  // solid shape with no antialias seams.
  final blockSize = module * 1.04;
  for (var y = 0; y < qr.size; y++) {
    for (var x = 0; x < qr.size; x++) {
      if (!qr.isDark(x, y) || inFinder(x, y)) continue;
      final center = Offset(
        qrRect.left + (x + 0.5) * module,
        qrRect.top + (y + 0.5) * module,
      );
      canvas.drawRect(
        Rect.fromCenter(center: center, width: blockSize, height: blockSize),
        blockPaint,
      );
    }
  }

  // Solid flat finders: rounded-square ring and centre dot.
  final finderPaint = Paint()
    ..color = colors.finder
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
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
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addRRect(RRect.fromRectAndRadius(outer, Radius.circular(module * 2)))
      ..addRRect(
        RRect.fromRectAndRadius(
          outer.deflate(module),
          Radius.circular(module * 1.35),
        ),
      );
    canvas
      ..drawPath(ring, finderPaint)
      ..drawCircle(outer.center, module * 1.5, finderPaint);
  }

  // Compact 7×7 clearing blends into the ground, with no visible frame.
  final clearing = geometry.clearingRect;
  final clearingRRect = RRect.fromRectAndRadius(
    clearing,
    Radius.circular(clearing.width * _clearingCornerFraction),
  );
  canvas.drawRRect(clearingRRect, Paint()..color = colors.background);

  if (drawIcon && appIcon != null) {
    final iconRect = _iconRect(clearing);
    final iconRRect = RRect.fromRectAndRadius(
      iconRect,
      Radius.circular(iconRect.width * _iconCornerFraction),
    );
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
}

/// A widget wrapper for [paintShareQrBadge] used inside Flutter artwork (the
/// khatmah certificate). The app icon is painted as an asset overlay so the
/// artwork stays crisp and never needs a network or plugin.
class ShareQrBadge extends StatelessWidget {
  /// Creates a QR badge of [size] logical pixels.
  const ShareQrBadge({required this.size, this.palette, super.key});

  /// Square size in logical pixels.
  final double size;

  /// Optional colour override; defaults to [ShareQrPalette.of] of the theme.
  final ShareQrPalette? palette;

  @override
  Widget build(BuildContext context) {
    final colors = palette ?? ShareQrPalette.of(Theme.of(context).brightness);
    final geometry = ShareQrGeometry.of(Rect.fromLTWH(0, 0, size, size));
    final iconRect = _iconRect(geometry.clearingRect);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: <Widget>[
          Positioned.fill(
            child: CustomPaint(painter: _ShareQrPainter(palette: colors)),
          ),
          Positioned.fromRect(
            rect: iconRect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(
                iconRect.width * _iconCornerFraction,
              ),
              child: Image.asset(
                'assets/icon/app_icon.png',
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareQrPainter extends CustomPainter {
  const _ShareQrPainter({required this.palette});

  final ShareQrPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    paintShareQrBadge(
      canvas,
      rect: Offset.zero & size,
      palette: palette,
      drawIcon: false,
    );
  }

  @override
  bool shouldRepaint(covariant _ShareQrPainter oldDelegate) =>
      oldDelegate.palette != palette;
}
