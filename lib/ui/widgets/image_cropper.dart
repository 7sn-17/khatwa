import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/l10n/app_localizations.dart';
import 'package:khatwa/ui/widgets/khatwa_widgets.dart';
import 'package:khatwa/ui/widgets/navigation_and_feedback.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The guide drawn over the picture while it is being framed.
enum CropShape {
  /// A circle — the profile and group pictures are drawn in one.
  circle,

  /// A rounded square — for a picture that is shown as a tile.
  square,
}

/// Where the picture sits inside the square crop window.
///
/// The preview and the exported file are produced from this one geometry, so
/// what the member framed is exactly what is uploaded: the painter draws the
/// image with it, and [sourceRect] maps the window back onto the source pixels.
@immutable
class CropGeometry {
  /// Creates a geometry.
  const CropGeometry({
    required this.scale,
    required this.centre,
    this.quarterTurns = 0,
  });

  /// The starting geometry: the picture covers the window, centred.
  factory CropGeometry.initial(Size image, double viewport) => CropGeometry(
    scale: minScale(image, viewport),
    centre: Offset(viewport / 2, viewport / 2),
  ).clamped(image, viewport);

  /// Viewport pixels per source pixel.
  final double scale;

  /// The picture's centre, in the square window's coordinates.
  final Offset centre;

  /// Clockwise quarter turns (0–3).
  final int quarterTurns;

  /// The closest zoom that still covers the whole window.
  static double minScale(Size image, double viewport) {
    final shorter = math.min(image.width, image.height);
    if (shorter <= 0 || viewport <= 0) return 1;
    return viewport / shorter;
  }

  /// How far in the member may zoom (8× the cover scale).
  static const double maxZoom = 8;

  /// The same geometry rotated by [turns] quarter turns.
  CropGeometry turned(int turns) => CropGeometry(
    scale: scale,
    centre: centre,
    quarterTurns: (turns % 4 + 4) % 4,
  );

  /// Follows a pinch/pan that started at [startFocal] and now sits at [focal],
  /// with [factor] as the scale change since it began.
  ///
  /// The point under the fingers is the point that stays under them — the
  /// behaviour every photo editor has.
  CropGeometry follow(
    Offset startFocal,
    Offset focal,
    double factor,
    Size image,
    double viewport,
  ) {
    final min = minScale(image, viewport);
    final next = (scale * factor).clamp(min, min * maxZoom);
    final k = next / scale;
    final moved = focal + (centre - startFocal) * k;
    return CropGeometry(
      scale: next,
      centre: moved,
      quarterTurns: quarterTurns,
    ).clamped(image, viewport);
  }

  /// Keeps the picture covering the window: no empty corner can ever be
  /// captured, and the zoom stays inside its range.
  CropGeometry clamped(Size image, double viewport) {
    final min = minScale(image, viewport);
    final zoom = scale.clamp(min, min * maxZoom);
    final odd = quarterTurns.isOdd;
    final halfWidth = (odd ? image.height : image.width) * zoom / 2;
    final halfHeight = (odd ? image.width : image.height) * zoom / 2;
    return CropGeometry(
      scale: zoom,
      centre: Offset(
        _clampAxis(centre.dx, halfWidth, viewport),
        _clampAxis(centre.dy, halfHeight, viewport),
      ),
      quarterTurns: quarterTurns,
    );
  }

  /// The part of the source image that fills the window.
  ///
  /// A quarter turn keeps the result axis-aligned — rotating a square by 90°
  /// and taking its bounds is the square itself — so the export is one plain
  /// `drawImageRect`, never a re-compression of the preview.
  Rect sourceRect(Size image, double viewport) {
    Offset toImage(Offset point) {
      final d = (point - centre) / scale;
      final angle = -quarterTurns * math.pi / 2;
      final c = math.cos(angle);
      final s = math.sin(angle);
      return Offset(
        d.dx * c - d.dy * s + image.width / 2,
        d.dx * s + d.dy * c + image.height / 2,
      );
    }

    final corners = <Offset>[
      toImage(Offset.zero),
      toImage(Offset(viewport, 0)),
      toImage(Offset(0, viewport)),
      toImage(Offset(viewport, viewport)),
    ];
    final xs = corners.map((point) => point.dx);
    final ys = corners.map((point) => point.dy);
    return Rect.fromLTRB(
      xs.reduce(math.min).clamp(0.0, image.width),
      ys.reduce(math.min).clamp(0.0, image.height),
      xs.reduce(math.max).clamp(0.0, image.width),
      ys.reduce(math.max).clamp(0.0, image.height),
    );
  }

  static double _clampAxis(double value, double half, double viewport) {
    if (half <= viewport / 2) return viewport / 2;
    return value.clamp(viewport - half, half);
  }

  @override
  bool operator ==(Object other) =>
      other is CropGeometry &&
      other.scale == scale &&
      other.centre == centre &&
      other.quarterTurns == quarterTurns;

  @override
  int get hashCode => Object.hash(scale, centre, quarterTurns);
}

/// Opens the editor and returns the cropped PNG, or null when it was closed.
///
/// The square result is what every avatar in the app expects: the circle is a
/// guide, so the same file can be shown as a circle or a tile without the
/// corners having been baked away.
Future<Uint8List?> showImageCropper(
  BuildContext context, {
  required Uint8List bytes,
  CropShape shape = CropShape.circle,
}) {
  return Navigator.of(context).push<Uint8List>(
    KhatwaSubRoute<Uint8List>(
      builder: (_) => _ImageCropperScreen(bytes: bytes, shape: shape),
    ),
  );
}

/// The full-screen editor: the picture, a dimmed guide, rotate, and «تم».
class _ImageCropperScreen extends StatefulWidget {
  const _ImageCropperScreen({required this.bytes, required this.shape});

  final Uint8List bytes;
  final CropShape shape;

  @override
  State<_ImageCropperScreen> createState() => _ImageCropperScreenState();
}

class _ImageCropperScreenState extends State<_ImageCropperScreen> {
  /// The source is decoded at this many pixels across: a phone photo's own
  /// detail, bounded so a 12-megapixel surface is never held for one picture.
  static const int _decodeWidth = 4096;

  /// The export's hard ceiling. The output is the **crop's own** resolution —
  /// never upscaled, never flattened to a fixed square — so a member's picture
  /// keeps the detail they chose (owner, 2026-12-16: the previous fixed 720px
  /// export was soft the moment it was opened full screen).
  static const double _maxOutputSide = 4096;

  ui.Image? _image;
  bool _failed = false;
  bool _exporting = false;

  double? _side;
  double? _scale;
  Offset? _centre;
  int _turns = 0;

  CropGeometry? _gestureStart;
  Offset _gestureFocal = Offset.zero;

  @override
  void initState() {
    super.initState();
    unawaited(_decode());
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _decode() async {
    try {
      // A camera photo is decoded at a bounded width: the editor never needs
      // more than a couple of thousand pixels, and a phone should not hold a
      // 12-megapixel surface for a profile picture.
      final codec = await ui.instantiateImageCodec(
        widget.bytes,
        targetWidth: _decodeWidth,
      );
      final frame = await codec.getNextFrame();
      if (!mounted) {
        frame.image.dispose();
        return;
      }
      setState(() => _image = frame.image);
    } on Object {
      if (mounted) setState(() => _failed = true);
    }
  }

  Size get _imageSize {
    final image = _image!;
    return Size(image.width.toDouble(), image.height.toDouble());
  }

  CropGeometry get _geometry =>
      CropGeometry(scale: _scale!, centre: _centre!, quarterTurns: _turns);

  /// The window is square; its size is fixed once the layout is known.
  void _fitTo(double side) {
    final changed = _side != side;
    _side = side;
    if (changed || _scale == null) {
      final geometry = CropGeometry.initial(_imageSize, side);
      _scale = geometry.scale;
      _centre = geometry.centre;
    }
  }

  void _apply(CropGeometry geometry) {
    setState(() {
      _scale = geometry.scale;
      _centre = geometry.centre;
      _turns = geometry.quarterTurns;
    });
  }

  void _rotate() {
    _apply(_geometry.turned(_turns + 1).clamped(_imageSize, _side!));
  }

  Future<void> _confirm() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final bytes = await _export();
      if (!mounted) return;
      if (bytes == null) {
        setState(() => _exporting = false);
        return;
      }
      Navigator.of(context).pop(bytes);
    } on Object {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<Uint8List?> _export() async {
    final image = _image;
    final side = _side;
    if (image == null || side == null || _scale == null) return null;
    final source = _geometry
        .clamped(_imageSize, side)
        .sourceRect(_imageSize, side);
    if (source.width <= 0 || source.height <= 0) return null;
    // The crop's own pixels, bounded — and never upscaled: a small crop stays
    // small and sharp rather than being blown up to a soft square.
    final outputSide = math.min(
      _maxOutputSide,
      math.max(source.width, source.height),
    );
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      image,
      source,
      ui.Rect.fromLTWH(0, 0, outputSide, outputSide),
      ui.Paint()
        ..filterQuality = ui.FilterQuality.high
        ..isAntiAlias = true,
    );
    final picture = recorder.endRecording();
    final cropped = await picture.toImage(
      outputSide.toInt(),
      outputSide.toInt(),
    );
    try {
      final data = await cropped.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) return null;
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } finally {
      cropped.dispose();
      picture.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      // An editor is a dark room by design: the picture is the only colour on
      // screen, in both app modes.
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _TopBar(
              title: l10n.cropTitle,
              onClose: () => Navigator.of(context).pop(),
            ),
            Expanded(child: _editor(l10n)),
            if (_image != null && !_failed)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 4),
                child: Text(
                  l10n.cropHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    height: 1.7,
                    color: Colors.white.withValues(alpha: 0.72),
                    fontFamily: AppTheme.fontFamily,
                  ),
                ),
              ),
            _bottomBar(l10n),
          ],
        ),
      ),
    );
  }

  Widget _editor(AppLocalizations l10n) {
    if (_failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Text(
            l10n.cropFailed,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14,
              height: 1.8,
              color: Colors.white.withValues(alpha: 0.8),
              fontFamily: AppTheme.fontFamily,
            ),
          ),
        ),
      );
    }
    final image = _image;
    if (image == null) {
      return const Center(child: KhatwaSpinner(color: Colors.white, size: 24));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        _fitTo(side);
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: GestureDetector(
              onScaleStart: (details) {
                _gestureStart = _geometry;
                _gestureFocal = details.localFocalPoint;
              },
              onScaleUpdate: (details) {
                final start = _gestureStart;
                if (start == null) return;
                _apply(
                  start.follow(
                    _gestureFocal,
                    details.localFocalPoint,
                    details.scale,
                    _imageSize,
                    side,
                  ),
                );
              },
              onScaleEnd: (_) => _gestureStart = null,
              child: CustomPaint(
                painter: _CropPainter(
                  image: image,
                  geometry: _geometry,
                  shape: widget.shape,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _bottomBar(AppLocalizations l10n) {
    final enabled = _image != null && !_failed && !_exporting;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      child: Row(
        children: <Widget>[
          _RoundButton(
            icon: LucideIcons.rotateCw,
            tooltip: l10n.cropRotate,
            onPressed: enabled ? _rotate : null,
          ),
          const SizedBox(width: 14),
          Expanded(
            child: KhatwaGoldButton(
              label: l10n.done,
              icon: LucideIcons.check,
              onPressed: enabled ? _confirm : null,
              busy: _exporting,
              busyLabel: l10n.cropPreparing,
            ),
          ),
        ],
      ),
    );
  }
}

/// The editor's top bar: closing is the only way out without an image.
class _TopBar extends StatelessWidget {
  const _TopBar({required this.title, required this.onClose});

  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: onClose,
            tooltip: AppLocalizations.of(context).cancel,
            icon: const Icon(LucideIcons.x, color: Colors.white, size: 22),
          ),
          Expanded(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                fontFamily: AppTheme.fontFamily,
              ),
            ),
          ),
          const SizedBox(width: 48),
        ],
      ),
    );
  }
}

/// A round ghost control (the rotate button).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white.withValues(alpha: 0.12),
        shape: const CircleBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(
              icon,
              size: 22,
              color: onPressed == null
                  ? Colors.white.withValues(alpha: 0.4)
                  : Colors.white,
            ),
          ),
        ),
      ),
    );
  }
}

/// Draws the picture, dims everything outside the guide, and strokes it.
class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.image,
    required this.geometry,
    required this.shape,
  });

  final ui.Image image;
  final CropGeometry geometry;
  final CropShape shape;

  @override
  void paint(ui.Canvas canvas, Size size) {
    final imageSize = Size(image.width.toDouble(), image.height.toDouble());
    final window = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(window)
      ..translate(geometry.centre.dx, geometry.centre.dy)
      ..rotate(geometry.quarterTurns * math.pi / 2)
      ..scale(geometry.scale)
      ..drawImage(
        image,
        Offset(-imageSize.width / 2, -imageSize.height / 2),
        ui.Paint()..filterQuality = ui.FilterQuality.medium,
      )
      ..restore();

    final guide = _guidePath(size);
    final shade = ui.Path.combine(
      ui.PathOperation.difference,
      ui.Path()..addRect(window),
      guide,
    );
    canvas
      ..drawPath(shade, ui.Paint()..color = const Color(0x99000000))
      ..drawPath(
        guide,
        ui.Paint()
          ..style = ui.PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Colors.white,
      );

    // The rule of thirds, faint: three pairs of lines inside the window.
    final faint = ui.Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 0.8;
    for (var i = 1; i < 3; i++) {
      final at = size.width * i / 3;
      canvas
        ..drawLine(Offset(at, 0), Offset(at, size.height), faint)
        ..drawLine(Offset(0, at), Offset(size.width, at), faint);
    }
  }

  ui.Path _guidePath(Size size) {
    final window = Offset.zero & size;
    if (shape == CropShape.square) {
      return ui.Path()..addRRect(
        ui.RRect.fromRectAndRadius(
          window.deflate(1),
          ui.Radius.circular(size.width * 0.16),
        ),
      );
    }
    return ui.Path()
      ..addOval(Rect.fromCircle(center: window.center, radius: size.width / 2));
  }

  @override
  bool shouldRepaint(covariant _CropPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.geometry != geometry ||
      oldDelegate.shape != shape;
}
