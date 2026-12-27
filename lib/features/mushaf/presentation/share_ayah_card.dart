import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:khatwa/features/mushaf/data/reader_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// The share card: one ayah in its own mushaf script, its reference, and a
/// very small QR badge beside the reference.
///
/// Drawn with a painter rather than captured from a widget, on purpose: the
/// export is then a pure function of the ayah, the reader appearance and the
/// fonts, with no dependency on what happens to be on screen. The card uses
/// the **exact selected reader appearance** — the same paper gradient, ink and
/// accent the reader shows and the page share captures — for all sixteen
/// bundled appearances (light and dark).
///
/// The card **is** the image: the paper runs edge to edge with no frame, no
/// inner rule and no letterboxing (owner, 2026-12-16c). The ayah is the centre
/// of it, the whole block is centred on the card, and the card grows with the
/// ayah — so a long verse is never clipped and a short one is never lost in
/// paper. The QR badge sits small in the corner beside the reference line and
/// carries no slogan/subtitle; it never overlaps or distracts from the ayah.
///
/// The script is the **page's own glyph stream in the page's own font** — a
/// glyph means nothing outside it — so the card shows the printed Quran, not a
/// screenshot and not a re-typed approximation.
abstract final class MushafAyahCard {
  /// The card's width in export pixels.
  static const double width = 1080;

  /// The card's margin from its own edge to the text.
  static const double padding = 96;

  /// The ayah's type size.
  static const double glyphSize = 52;

  /// The reference's type size.
  static const double referenceSize = 30;

  /// The QR badge's size: very small, in the corner beside the reference.
  static const double qrSize = 80;

  /// The shortest card. A one-line ayah still gets a card of its own
  /// proportions rather than a strip of paper.
  static const double minHeight = 760;

  /// Default light values kept for callers/tests that reference the old
  /// constants; [render] uses the actual [ReaderTheme].
  static const Color paper = Color(0xFFFBF7EE);
  static const Color ink = Color(0xFF14110B);
  static const Color accent = Color(0xFF14603F);
  static const Color muted = Color(0xFF6B6558);
  static const Color rule = Color(0x338A6A2F);

  /// How far the ayah stands from its reference/QR row.
  static const double _ayahGap = 46;

  /// The exact reader paper gradient for [theme].
  static List<Color> backgroundFor(ReaderTheme theme) => theme.bg;

  /// The exact reader ink for [theme].
  static Color inkFor(ReaderTheme theme) => theme.ink;

  /// The exact reader accent for [theme].
  static Color accentFor(ReaderTheme theme) => theme.accent;

  /// The hairline colour derived from the theme accent (kept for parity).
  static Color ruleFor(ReaderTheme theme) =>
      theme.accent.withValues(alpha: theme.isDark ? 0.30 : 0.20);

  /// The QR palette that matches the reader appearance's brightness.
  static ShareQrPalette qrPaletteFor(ReaderTheme theme) =>
      ShareQrPalette.of(theme.isDark ? Brightness.dark : Brightness.light);

  /// The height the card will take for [glyphs]: it grows with the ayah, so a
  /// long verse is never clipped and a short one is never lost in paper.
  static double heightFor(String glyphs, TextStyle style) {
    final painter = _ayahPainter(glyphs, style);
    return _heightFor(painter.height);
  }

  static double _heightFor(double ayahHeight) {
    final rowHeight = math.max(referenceSize * 1.35, qrSize);
    final block = ayahHeight + _ayahGap + rowHeight;
    return math.max(minHeight, block + padding * 2);
  }

  static TextPainter _ayahPainter(String glyphs, TextStyle style) =>
      TextPainter(
        text: TextSpan(text: glyphs, style: style),
        textDirection: TextDirection.rtl,
        textAlign: TextAlign.center,
      )..layout(maxWidth: width - padding * 2);

  /// Paints the card and returns it as an opaque PNG file, or null when it
  /// could not be encoded whole.
  ///
  /// [reference] is the ayah's own reference; [theme] is the selected reader
  /// appearance whose exact colours and QR brightness are used.
  static Future<File?> render({
    required String glyphs,
    required String fontFamily,
    required String reference,
    ReaderTheme theme = readerThemeLight,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final style = TextStyle(
      fontFamily: fontFamily,
      fontSize: glyphSize,
      height: 1.95,
      color: inkFor(theme),
    );
    final ayah = _ayahPainter(glyphs, style);

    // Leave enough side room beside the reference so the small corner QR can
    // never overlap the reference text on any card.
    const referenceMaxWidth = width - padding * 2 - qrSize - 48;
    final referencePainter = TextPainter(
      text: TextSpan(
        text: reference,
        style: TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: referenceSize,
          fontWeight: FontWeight.w600,
          color: accentFor(theme),
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: referenceMaxWidth);

    final rowHeight = math.max(referencePainter.height, qrSize);
    final block = ayah.height + _ayahGap + rowHeight;
    final height = math.max(minHeight, block + padding * 2);
    final ayahY = (height - block) / 2;
    final rowTop = ayahY + ayah.height + _ayahGap;
    final referenceY = rowTop + (rowHeight - referencePainter.height) / 2;
    const qrX = width - padding * 0.5 - qrSize;
    final qrY = rowTop + (rowHeight - qrSize) / 2;

    ui.Image? icon;
    try {
      final mark = await _appIcon();
      icon = mark;
      final recorder = ui.PictureRecorder();
      final bg = backgroundFor(theme);
      final canvas = ui.Canvas(recorder)
        ..drawRect(
          Rect.fromLTWH(0, 0, width, height),
          Paint()
            ..shader = ui.Gradient.linear(Offset.zero, Offset(0, height), bg),
        );
      ayah.paint(canvas, Offset(padding, ayahY));
      referencePainter.paint(
        canvas,
        Offset((width - referencePainter.width) / 2, referenceY),
      );
      paintShareQrBadge(
        canvas,
        rect: Rect.fromLTWH(qrX, qrY, qrSize, qrSize),
        appIcon: icon,
        palette: qrPaletteFor(theme),
      );

      final image = await recorder.endRecording().toImage(
        width.round(),
        height.round(),
      );
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) return null;
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        if (!isCompletePng(bytes)) return null;
        return await _write(
          bytes,
          'khatwa-ayah.png',
          directoryProvider: directoryProvider,
        );
      } finally {
        image.dispose();
      }
    } on Object {
      return null;
    } finally {
      icon?.dispose();
    }
  }

  /// The app's mark, or a one-pixel blank when the asset cannot be read.
  static Future<ui.Image> _appIcon() async {
    try {
      final data = await rootBundle.load('assets/icon/app_icon.png');
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
      );
      final frame = await codec.getNextFrame();
      return frame.image;
    } on Object {
      final recorder = ui.PictureRecorder();
      return recorder.endRecording().toImageSync(1, 1);
    }
  }

  /// Writes a share artefact into the OS temporary directory.
  static Future<File?> _write(
    Uint8List bytes,
    String name, {
    Future<Directory> Function()? directoryProvider,
  }) async {
    try {
      final Directory directory;
      if (directoryProvider != null) {
        final base = await directoryProvider();
        directory = Directory('${base.path}/share');
      } else {
        final temp = await getTemporaryDirectory();
        directory = Directory('${temp.path}/share');
      }
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final target = File('${directory.path}/$name');
      await target.writeAsBytes(bytes, flush: true);
      return target;
    } on Object {
      return null;
    }
  }
}
