import 'dart:io';
import 'dart:math' as math;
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
/// The card **is** the image: the paper runs edge to edge with no frame, no
/// inner rule and no letterboxing (owner, 2026-12-16c). The ayah is the centre
/// of it, the whole block is centred on the card, and the card grows with the
/// ayah — so a long verse is never clipped and a short one is never lost in
/// paper.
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

  /// The mark's type size.
  static const double markSize = 40;

  /// The slogan's type size.
  static const double sloganSize = 28;

  /// The shortest card. A one-line ayah still gets a card of its own
  /// proportions rather than a strip of paper.
  static const double minHeight = 640;

  /// The card's ground (paper, day and night alike: a shared card is read in
  /// someone else's chat, not in the sharer's theme).
  static const Color paper = Color(0xFFFBF7EE);

  /// The card's ink.
  static const Color ink = Color(0xFF14110B);

  /// The card's accent.
  static const Color accent = Color(0xFF14603F);

  /// The card's quiet second colour.
  static const Color muted = Color(0xFF6B6558);

  /// The card's ornament: one hairline between the ayah's reference and the
  /// app's own mark.
  static const Color rule = Color(0x338A6A2F);

  /// How far the ayah stands from its reference.
  static const double _ayahGap = 46;

  /// How far the reference stands from the ornament.
  static const double _ruleGap = 42;

  /// How far the ornament stands from the mark.
  static const double _markGap = 34;

  /// The height the card will take for [glyphs]: it grows with the ayah, so a
  /// long verse is never clipped and a short one is never lost in paper.
  static double heightFor(String glyphs, TextStyle style) {
    final painter = _ayahPainter(glyphs, style);
    return _heightFor(painter.height);
  }

  static double _heightFor(double ayahHeight) {
    final block =
        ayahHeight +
        _ayahGap +
        referenceSize * 1.35 +
        _ruleGap +
        2 +
        _markGap +
        markSize * 1.3 +
        10 +
        sloganSize * 1.3;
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

    final referencePainter = TextPainter(
      text: TextSpan(
        text: reference,
        style: const TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: referenceSize,
          fontWeight: FontWeight.w600,
          color: accent,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: width - padding * 2);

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
          fontSize: sloganSize,
          color: muted,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: width - padding * 2);

    // The whole composition is centred on the card: the ayah is its centre of
    // gravity, never a block pushed to the top with a void under it.
    final block =
        ayah.height +
        _ayahGap +
        referencePainter.height +
        _ruleGap +
        2 +
        _markGap +
        markSize * 1.3 +
        10 +
        sloganPainter.height;
    var y = (height - block) / 2;
    final ayahY = y;
    y += ayah.height + _ayahGap;
    final referenceY = y;
    y += referencePainter.height + _ruleGap;
    final ruleY = y;
    y += 2 + _markGap;
    final markY = y;
    final sloganY = markY + markSize * 1.3 + 10;

    // The mark's icon sits beside the name, both centred as one lockup.
    const iconSize = 68.0;
    const iconGap = 18.0;
    final lockupWidth = iconSize + iconGap + markPainter.width;
    final lockupLeft = (width - lockupWidth) / 2;
    const ruleWidth = 132.0;

    ui.Image? icon;
    try {
      final mark = await _appIcon();
      icon = mark;
      final recorder = ui.PictureRecorder();
      // Every draw the canvas itself makes is one cascade, and the text is
      // painted onto it afterwards: a painter cannot join a cascade, and a card
      // is one flat composition.
      final canvas = ui.Canvas(recorder)
        ..drawRect(Rect.fromLTWH(0, 0, width, height), Paint()..color = paper)
        ..drawRect(
          Rect.fromLTWH((width - ruleWidth) / 2, ruleY, ruleWidth, 2),
          Paint()..color = rule,
        )
        ..drawImageRect(
          mark,
          Rect.fromLTWH(0, 0, mark.width.toDouble(), mark.height.toDouble()),
          Rect.fromLTWH(lockupLeft, markY, iconSize, iconSize),
          Paint(),
        );
      ayah.paint(canvas, Offset(padding, ayahY));
      referencePainter.paint(
        canvas,
        Offset((width - referencePainter.width) / 2, referenceY),
      );
      markPainter.paint(
        canvas,
        Offset(
          lockupLeft + iconSize + iconGap,
          markY + (iconSize - markSize * 1.3) / 2,
        ),
      );
      sloganPainter.paint(
        canvas,
        Offset((width - sloganPainter.width) / 2, sloganY),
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
