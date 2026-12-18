import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_assets.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_colors.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_styles.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Paints one dhikr as the card image that the share sheet sends.
///
/// The image is drawn with a `PictureRecorder` rather than captured from the
/// reading list: it is always complete, never clipped by the viewport, and it
/// carries the small app icon + «خطوة» mark in the bottom-right corner. Light
/// and dark follow the active production tokens passed in [palette].
abstract final class AdhkarCardShare {
  const AdhkarCardShare._();

  /// Export width in pixels.
  static const double width = 1080;

  /// The card's internal inset.
  static const double padding = 84;

  /// Renders [item] to a complete PNG file, or null when it cannot be encoded.
  static Future<File?> render({
    required AdhkarItem item,
    required AdhkarPalette palette,
    required AdhkarVariant variant,
    required String appName,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final textStyle = TextStyle(
      fontFamily: 'IBM Plex Sans Arabic',
      fontFamilyFallback: AdhkarStyles.arabicFallback,
      fontSize: 46,
      height: 1.9,
      fontWeight: FontWeight.w600,
      color: palette.textPrimary,
    );
    final text = TextPainter(
      text: TextSpan(text: item.text, style: textStyle),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width - padding * 2);

    final reference = item.reference;
    final refPainter =
        reference == null || reference.trim().isEmpty
              ? null
              : TextPainter(
                  text: TextSpan(
                    text: reference,
                    style: TextStyle(
                      fontFamily: 'IBM Plex Sans Arabic',
                      fontSize: 27,
                      fontWeight: FontWeight.w600,
                      color: palette.softGold,
                    ),
                  ),
                  textDirection: TextDirection.rtl,
                )
          ..layout(maxWidth: width - padding * 2);

    final height = math
        .max(
          1180.0,
          text.height + (refPainter == null ? 0 : refPainter.height + 26) + 480,
        )
        .toDouble();

    ui.Image? landscape;
    ui.Image? ornament;
    ui.Image? appIcon;
    try {
      landscape = await _assetImage(
        AdhkarAssets.landscape(variant),
        targetWidth: width.round(),
      );
      ornament = await _assetImage(
        AdhkarAssets.cornerOrnament(variant),
        targetWidth: 220,
      );
      appIcon = await _assetImage('assets/icon/app_icon.png', targetWidth: 72);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final card = RRect.fromRectAndRadius(
        const Rect.fromLTWH(0, 0, width, height),
        const Radius.circular(34),
      );
      canvas
        ..drawRRect(card, Paint()..color = palette.card)
        ..save()
        ..clipRRect(card);

      // The approved corner artwork, kept subtle behind the text.
      if (ornament != null) {
        final ow = 220.0;
        final oh = ow / AdhkarAssets.ornamentAspect;
        canvas
          ..saveLayer(
            Rect.fromLTWH(0, 0, ow, oh),
            Paint()..color = Colors.white.withValues(alpha: 0.88),
          )
          ..drawImageRect(
            ornament,
            Rect.fromLTWH(
              0,
              0,
              ornament.width.toDouble(),
              ornament.height.toDouble(),
            ),
            Rect.fromLTWH(0, 0, ow, oh),
            Paint(),
          )
          ..restore();
      }

      // The approved landscape slice sits at the foot of the card, dimmed so
      // the words and the brand mark stay clear.
      if (landscape != null) {
        final lh = width * AdhkarAssets.landscapeHeightRatio;
        final dst = Rect.fromLTWH(0, height - lh, width, lh);
        canvas
          ..saveLayer(
            dst,
            Paint()..color = Colors.white.withValues(alpha: 0.58),
          )
          ..drawImageRect(
            landscape,
            Rect.fromLTWH(
              0,
              0,
              landscape.width.toDouble(),
              landscape.height.toDouble(),
            ),
            dst,
            Paint(),
          )
          ..restore();
      }

      // The dhikr itself, centred in the upper body of the card.
      final block =
          text.height + (refPainter == null ? 0 : 26 + refPainter.height);
      var y = (height - 190 - block) / 2;
      text.paint(canvas, Offset((width - text.width) / 2, y));
      y += text.height;
      if (refPainter != null) {
        y += 26;
        refPainter.paint(canvas, Offset((width - refPainter.width) / 2, y));
      }

      // The app mark: a small icon + «خطوة» in the bottom-right corner, on a
      // quiet card-coloured plate so it stays legible over the artwork.
      final namePainter = TextPainter(
        text: TextSpan(
          text: appName,
          style: TextStyle(
            fontFamily: 'IBM Plex Sans Arabic',
            fontSize: 32,
            fontWeight: FontWeight.w800,
            color: palette.textPrimary,
          ),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      const iconSize = 58.0;
      const gap = 12.0;
      final plateW = 24 + iconSize + gap + namePainter.width + 24;
      const plateH = 88.0;
      final plate = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          width - plateW - 38,
          height - plateH - 34,
          plateW,
          plateH,
        ),
        const Radius.circular(24),
      );
      canvas
        ..drawRRect(
          plate,
          Paint()..color = palette.card.withValues(alpha: 0.94),
        )
        ..drawRRect(
          plate,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2
            ..color = palette.divider,
        );
      if (appIcon != null) {
        final ix = width - plateW - 38 + 24;
        final iy = height - plateH - 34 + (plateH - iconSize) / 2;
        canvas.drawImageRect(
          appIcon,
          Rect.fromLTWH(
            0,
            0,
            appIcon.width.toDouble(),
            appIcon.height.toDouble(),
          ),
          Rect.fromLTWH(ix, iy, iconSize, iconSize),
          Paint(),
        );
      }
      namePainter.paint(
        canvas,
        Offset(
          width - plateW - 38 + 24 + iconSize + gap,
          height - plateH - 34 + (plateH - namePainter.height) / 2,
        ),
      );

      canvas
        ..restore()
        ..drawRRect(
          card,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..color = palette.gold.withValues(alpha: 0.72),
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
        final base = await (directoryProvider ?? getTemporaryDirectory)();
        final dir = Directory('${base.path}/share');
        if (!dir.existsSync()) dir.createSync(recursive: true);
        final safeId = item.id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
        final file = File('${dir.path}/khatwa-dhikr-$safeId.png');
        await file.writeAsBytes(bytes, flush: true);
        return file;
      } finally {
        image.dispose();
      }
    } on Object {
      return null;
    } finally {
      landscape?.dispose();
      ornament?.dispose();
      appIcon?.dispose();
    }
  }

  /// Opens the system share sheet with the rendered card image; the dhikr text
  /// travels as the caption only (the image is the primary payload).
  static Future<bool> share({
    required AdhkarItem item,
    required AdhkarPalette palette,
    required AdhkarVariant variant,
    required String appName,
  }) async {
    final file = await render(
      item: item,
      palette: palette,
      variant: variant,
      appName: appName,
    );
    if (file == null) return false;
    await SharePlus.instance.share(
      ShareParams(
        files: <XFile>[XFile(file.path, mimeType: 'image/png')],
        text: item.text,
      ),
    );
    return true;
  }

  static Future<ui.Image?> _assetImage(String path, {int? targetWidth}) async {
    try {
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: targetWidth,
      );
      final frame = await codec.getNextFrame();
      return frame.image;
    } on Object {
      return null;
    }
  }
}
