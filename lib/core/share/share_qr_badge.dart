import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:khatwa/core/share/qr_code.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// The colours of one shared QR badge.
///
/// The gradient, quiet tile, wave and border are all parameters so the badge
/// can always be re-coloured from the app palette without touching its geometry
/// or scannability. [khatwa] is the default light palette: the app's deep
/// emerald-to-emerald gradient with a soft white and black wave on a light
/// quiet tile. [dark] is the matching night palette.
class ShareQrPalette {
  /// Creates a palette.
  const ShareQrPalette({
    required this.background,
    required this.gradientStart,
    required this.gradientMid,
    required this.gradientEnd,
    required this.waveLight,
    required this.waveDark,
    required this.nameColor,
    required this.borderColor,
  });

  /// Quiet tile behind the code and the centre mark.
  final Color background;

  /// Gradient start (top-left).
  final Color gradientStart;

  /// Gradient middle.
  final Color gradientMid;

  /// Gradient end (bottom-right).
  final Color gradientEnd;

  /// Light wave tone laid over the green gradient.
  final Color waveLight;

  /// Dark wave tone laid over the green gradient.
  final Color waveDark;

  /// App-name ink under the icon.
  final Color nameColor;

  /// Hairline around the rounded quiet tile.
  final Color borderColor;

  /// The default light Khatwa palette, derived from the production tokens.
  static final ShareQrPalette khatwa = ShareQrPalette(
    background: KhatwaColors.lightCard,
    gradientStart: KhatwaColors.heroDeep,
    gradientMid: KhatwaColors.emerald,
    gradientEnd: const Color(0xFF1E8A70),
    waveLight: Colors.white,
    waveDark: const Color(0xFF04231D),
    nameColor: KhatwaColors.heroDeep,
    borderColor: KhatwaColors.gold.withValues(alpha: 0.32),
  );

  /// The night palette: a dark quiet tile with bright mint modules.
  static final ShareQrPalette dark = ShareQrPalette(
    background: KhatwaColors.darkCard,
    gradientStart: const Color(0xFFF2FFF9),
    gradientMid: const Color(0xFFB7F7E3),
    gradientEnd: const Color(0xFF2FBF9B),
    waveLight: Colors.white,
    waveDark: const Color(0xFF04241E),
    nameColor: KhatwaColors.darkInk,
    borderColor: KhatwaColors.gold.withValues(alpha: 0.42),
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
    // A compact 9×9-module clearing in the middle, fitted around the app
    // icon and name: enough room for both while keeping finders, timing and
    // alignment clear and leaving more of the code intact.
    const clearingModules = 9;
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
  final maxTextWidth = clearing.width * 0.86;
  var fontSize = clearing.width * 0.20;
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
  final iconSize = clearing.width * 0.44;
  final gap = clearing.width * 0.05;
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

  // Finder centres: rounded outer ring, quiet inner ring, centre dot. They are
  // painted in one layer with the modules so the wave overlay lands only on
  // the code itself and never on the white quiet areas.
  final finders = <(Rect, Rect)>[];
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
    finders.add((outer, inner));
  }

  bool inFinder(int x, int y) {
    final last = qr.size - 7;
    return (x < 7 && y < 7) || (x >= last && y < 7) || (x < 7 && y >= last);
  }

  canvas.saveLayer(qrRect, Paint());
  for (final (outer, _) in finders) {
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
      ..drawPath(ring, fill)
      ..drawCircle(outer.center, module * 1.5, fill);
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

  // The gradient carries a soft white and black wave over the green; srcATop
  // keeps every wave pixel inside the modules and finders, never the quiet
  // tile around them.
  _paintRibbon(
    canvas,
    qrRect,
    vertical: 0.30,
    amplitude: 0.085,
    thickness: qrRect.width * 0.10,
    color: colors.waveLight,
    alpha: 0.22,
    flip: false,
  );
  _paintRibbon(
    canvas,
    qrRect,
    vertical: 0.62,
    amplitude: 0.070,
    thickness: qrRect.width * 0.075,
    color: colors.waveLight,
    alpha: 0.10,
    flip: true,
  );
  _paintRibbon(
    canvas,
    qrRect,
    vertical: 0.50,
    amplitude: 0.090,
    thickness: qrRect.width * 0.11,
    color: colors.waveDark,
    alpha: 0.24,
    flip: true,
  );
  canvas.restore();

  // Carve the finders' white inner rings after the wave so they stay crisp,
  // then restore the gradient centre dot over the ring.
  final dotFill = Paint()
    ..shader = gradient
    ..style = PaintingStyle.fill
    ..isAntiAlias = true;
  for (final (outer, inner) in finders) {
    canvas
      ..drawRRect(
        RRect.fromRectAndRadius(inner, Radius.circular(module * 1.35)),
        Paint()..color = colors.background,
      )
      ..drawCircle(outer.center, module * 1.5, dotFill);
  }

  // Compact centre clearing: no visible frame, just a fitted quiet patch.
  final clearing = geometry.clearingRect;
  final clearingRRect = RRect.fromRectAndRadius(
    clearing,
    Radius.circular(clearing.width * 0.30),
  );
  canvas.drawRRect(clearingRRect, Paint()..color = colors.background);

  final center = _centerLayout(clearing, appName, colors);
  if (drawIcon) {
    final iconRect = center.iconRect;
    final iconRadius = Radius.circular(iconRect.width * 0.26);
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
  }
  if (drawName) {
    center.namePainter.paint(canvas, center.nameOffset);
  }
}

/// One soft wave ribbon laid across the QR code with [BlendMode.srcATop].
void _paintRibbon(
  Canvas canvas,
  Rect rect, {
  required double vertical,
  required double amplitude,
  required double thickness,
  required Color color,
  required double alpha,
  required bool flip,
}) {
  final w = rect.width;
  final h = rect.height;
  final base = rect.top + h * vertical;
  final amp = h * amplitude * (flip ? -1 : 1);
  final path = Path()
    ..moveTo(rect.left - w * 0.08, base + amp)
    ..cubicTo(
      rect.left + w * 0.22,
      base - amp,
      rect.left + w * 0.36,
      base + amp * 1.25,
      rect.left + w * 0.52,
      base,
    )
    ..cubicTo(
      rect.left + w * 0.70,
      base - amp * 1.1,
      rect.left + w * 0.82,
      base + amp,
      rect.right + w * 0.08,
      base - amp * 0.6,
    );
  canvas.drawPath(
    path,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: alpha)
      ..blendMode = BlendMode.srcATop
      ..isAntiAlias = true,
  );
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
    final colors = palette ?? ShareQrPalette.of(Theme.of(context).brightness);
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
            child: ClipRRect(
              borderRadius: BorderRadius.circular(center.iconRect.width * 0.26),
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
