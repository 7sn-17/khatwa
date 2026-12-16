import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// The share card: one ayah in its own mushaf script, its reference, and the
/// app's mark.
///
/// Drawn with a painter rather than captured from a widget, on purpose: the
/// export is then a pure function of the ayah and the fonts, with no dependency
/// on what happens to be on screen (the reader may be zoomed, or the member may
/// have scrolled the chrome away), and its geometry can be tested.
///
/// The script is the **page's own glyph stream in the page's own font** — a
/// glyph means nothing outside it — so the card shows the printed Quran, not a
/// screenshot and not a re-typed approximation.
abstract final class MushafAyahCard {
  /// The card's width in export pixels.
  static const double width = 1080;

  /// The card's padding.
  static const double padding = 88;

  /// The ayah's type size.
  static const double glyphSize = 52;

  /// The reference's type size.
  static const double referenceSize = 30;

  /// The mark's type size.
  static const double markSize = 40;

  /// The card's ground (paper, day and night alike: a shared card is read in
  /// someone else's chat, not in the sharer's theme).
  static const Color paper = Color(0xFFFBF7EE);

  /// The card's ink.
  static const Color ink = Color(0xFF14110B);

  /// The card's accent.
  static const Color accent = Color(0xFF14603F);

  /// The card's quiet second colour.
  static const Color muted = Color(0xFF6B6558);

  /// The height the card will take for [glyphs]: it grows with the ayah, so a
  /// long verse is never clipped and a short one is never lost in paper.
  static double heightFor(String glyphs, TextStyle style) {
    final painter = _ayahPainter(glyphs, style);
    return _heightFor(painter.height);
  }

  static double _heightFor(double ayahHeight) {
    const double footer = 96;
    final total =
        padding + ayahHeight + 48 + referenceSize * 1.4 + 64 + footer + padding;
    if (total < 780) return 780;
    return total;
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
  /// [appName] and [slogan] come from the caller's own localisation, so the
  /// card speaks the app's language; [reference] is the ayah's own reference.
  static Future<File?> render({
    required String glyphs,
    required String fontFamily,
    required String reference,
    required String appName,
    required String slogan,
  }) async {
    final style = TextStyle(
      fontFamily: fontFamily,
      fontSize: glyphSize,
      height: 1.95,
      color: ink,
    );
    final ayah = _ayahPainter(glyphs, style);
    final height = _heightFor(ayah.height);
    final baseline = height - padding - 48;
    const markX = width - padding;

    final referencePainter = TextPainter(
      text: TextSpan(
        text: reference,
        style: const TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: referenceSize,
          color: accent,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: width - padding * 2);
    final referenceY = padding + ayah.height + 48;

    final markPainter = TextPainter(
      text: TextSpan(
        text: appName,
        style: const TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: markSize,
          fontWeight: FontWeight.w800,
          color: ink,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: width - padding * 2);
    final sloganPainter = TextPainter(
      text: TextSpan(
        text: slogan,
        style: const TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: 28,
          color: muted,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: width - padding * 2);

    ui.Image? icon;
    try {
      final mark = await _appIcon();
      icon = mark;
      const markSizePx = 72.0;
      final recorder = ui.PictureRecorder();
      // Every draw the canvas itself makes is one cascade, and the text is
      // painted onto it afterwards: a painter cannot join a cascade, and a
      // cascade, and a card is one flat composition.
      final canvas = ui.Canvas(recorder)
        ..drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = paper)
        ..drawRect(
          Rect.fromLTWH(
            padding / 2,
            padding / 2,
            width - padding,
            height - padding,
          ),
          Paint()
            ..color = accent.withValues(alpha: 0.22)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2,
        )
        ..drawImageRect(
          mark,
          Rect.fromLTWH(0, 0, mark.width.toDouble(), mark.height.toDouble()),
          Rect.fromLTWH(padding, baseline, markSizePx, markSizePx),
          Paint(),
        );
      ayah.paint(canvas, const Offset(padding, padding));
      referencePainter.paint(
        canvas,
        Offset((width - referencePainter.width) / 2, referenceY),
      );
      markPainter.paint(canvas, Offset(markX - markPainter.width, baseline));
      sloganPainter.paint(
        canvas,
        Offset(markX - sloganPainter.width, baseline + 44),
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
        return await _write(bytes, 'khatwa-ayah.png');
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
  ///
  /// Never null, on purpose: the card's canvas draws the mark inside its single
  /// cascade, so there is nothing conditional to branch on — a card without the
  /// asset simply has no visible mark.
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
  static Future<File?> _write(Uint8List bytes, String name) async {
    try {
      final temp = await getTemporaryDirectory();
      final directory = Directory('${temp.path}/share');
      if (!directory.existsSync()) directory.createSync(recursive: true);
      final target = File('${directory.path}/$name');
      await target.writeAsBytes(bytes, flush: true);
      return target;
    } on Object {
      return null;
    }
  }
}
