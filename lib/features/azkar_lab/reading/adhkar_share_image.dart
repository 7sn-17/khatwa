import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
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
/// reading list: it is always complete, never clipped by the viewport, and its
/// footer pairs the app QR badge (icon, name and website) with the dhikr's
/// collection name and repetition count. Light and dark follow the active
/// production tokens passed in `palette`.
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
    String? title,
    String fontFamily = AdhkarStyles.arabicFontFamily,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final textStyle = TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: AdhkarStyles.arabicFallback,
      fontSize: 46,
      height: 1.7,
      fontWeight: FontWeight.w500,
      color: palette.textPrimary,
    );
    final text = TextPainter(
      text: TextSpan(text: item.text, style: textStyle),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
    )..layout(maxWidth: width - padding * 2);

    final prefix = item.prefix?.trim();
    final prefixPainter = prefix == null || prefix.isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: prefix,
              style: TextStyle(
                fontFamily: fontFamily,
                fontFamilyFallback: AdhkarStyles.arabicFallback,
                fontSize: 29,
                height: 1.5,
                color: palette.textMuted.withValues(alpha: 0.72),
              ),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          )..layout(maxWidth: width - padding * 2));

    final reference = item.reference?.trim();
    final refPainter = reference == null || reference.isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: reference,
              style: TextStyle(
                fontFamily: AdhkarStyles.uiFontFamily,
                fontFamilyFallback: AdhkarStyles.arabicFallback,
                fontSize: 27,
                fontWeight: FontWeight.w600,
                color: palette.softGold.withValues(alpha: 0.8),
              ),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          )..layout(maxWidth: width - padding * 2));

    final note = item.note?.trim();
    final notePainter = note == null || note.isEmpty
        ? null
        : (TextPainter(
            text: TextSpan(
              text: note,
              style: TextStyle(
                fontFamily: AdhkarStyles.uiFontFamily,
                fontFamilyFallback: AdhkarStyles.arabicFallback,
                fontSize: 25,
                height: 1.55,
                color: palette.textMuted.withValues(alpha: 0.86),
              ),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          )..layout(maxWidth: width - padding * 2));

    // The QR badge already carries the app icon and name, so the footer plate
    // keeps only the dhikr's collection name (when it adds information) and
    // its repetition count. No repeated mark beside it.
    const qrSize = 172.0;
    const footerMargin = 38.0;
    const plateGap = 20.0;
    final availablePlateWidth = width - footerMargin * 2 - qrSize - plateGap;
    final maxTextWidth = availablePlateWidth - 44;
    final headingText = title?.trim() ?? '';
    final heading = headingText.isEmpty || headingText == appName.trim()
        ? null
        : headingText;
    final countText = item.repeat == 1
        ? 'تُقال مرة واحدة'
        : 'تُقال ${_arabicDigits(item.repeat)} مرات';
    final footerHeading = heading == null
        ? null
        : (TextPainter(
            text: TextSpan(
              text: heading,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 29,
                fontWeight: FontWeight.w800,
                color: palette.textPrimary,
              ),
            ),
            textDirection: TextDirection.rtl,
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: maxTextWidth));
    final footerCount = TextPainter(
      text: TextSpan(
        text: countText,
        style: TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: 23,
          fontWeight: FontWeight.w600,
          color: palette.softGold,
        ),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxTextWidth);

    const topInset = 160.0;
    const footerGap = 28.0;
    const landscapeHeight = width * AdhkarAssets.landscapeHeightRatio;
    final block =
        (prefixPainter == null ? 0 : prefixPainter.height + 18) +
        text.height +
        (refPainter == null ? 0 : 24 + refPainter.height) +
        (notePainter == null ? 0 : 18 + notePainter.height);
    // Height follows the text: a short dhikr no longer sits inside a tall
    // empty card. The artwork remains a compact foot band, never a void.
    final height = math.max<double>(
      620,
      topInset + block + footerGap + landscapeHeight,
    );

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
      appIcon = await _assetImage('assets/icon/app_icon.png', targetWidth: 144);

      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final card = RRect.fromRectAndRadius(
        Rect.fromLTWH(0, 0, width, height),
        const Radius.circular(34),
      );
      canvas
        ..drawRRect(card, Paint()..color = palette.card)
        ..save()
        ..clipRRect(card);

      // The approved corner artwork, kept subtle behind the text.
      if (ornament != null) {
        const ow = 220.0;
        const oh = ow / AdhkarAssets.ornamentAspect;
        canvas
          ..saveLayer(
            const Rect.fromLTWH(0, 0, ow, oh),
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
            const Rect.fromLTWH(0, 0, ow, oh),
            Paint(),
          )
          ..restore();
      }

      // The approved landscape slice sits at the foot of the card, dimmed so
      // the words and the footer stay clear.
      if (landscape != null) {
        final dst = Rect.fromLTWH(
          0,
          height - landscapeHeight,
          width,
          landscapeHeight,
        );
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

      // The dhikr itself: the body area is measured from the top inset to the
      // artwork band, so the gaps above and below are proportional to the
      // actual text rather than a fixed 1180 px canvas.
      const bodyTop = topInset;
      final bodyBottom = height - landscapeHeight - footerGap;
      final bodyHeight = math.max(block, bodyBottom - bodyTop);
      var y = bodyTop + (bodyHeight - block) / 2;
      if (prefixPainter != null) {
        prefixPainter.paint(
          canvas,
          Offset((width - prefixPainter.width) / 2, y),
        );
        y += prefixPainter.height + 18;
      }
      text.paint(canvas, Offset((width - text.width) / 2, y));
      y += text.height;
      if (refPainter != null) {
        y += 24;
        refPainter.paint(canvas, Offset((width - refPainter.width) / 2, y));
        y += refPainter.height;
      }
      if (notePainter != null) {
        y += 18;
        notePainter.paint(canvas, Offset((width - notePainter.width) / 2, y));
      }

      // The footer: the unified QR badge on the left (RTL end) and the dhikr's
      // collection name + repetition count on a quiet plate to its right, both
      // inside the artwork band.
      final double textWidth = math.max(
        footerHeading?.width ?? 0.0,
        footerCount.width,
      );
      final double plateW = math.max<double>(textWidth + 44, 240);
      final double plateH = footerHeading == null ? 96.0 : 112.0;
      final footerBottom = height - 34;
      final plate = RRect.fromRectAndRadius(
        Rect.fromLTWH(
          width - plateW - footerMargin,
          footerBottom - plateH,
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
      paintShareQrBadge(
        canvas,
        rect: Rect.fromLTWH(
          footerMargin,
          footerBottom - qrSize,
          qrSize,
          qrSize,
        ),
        appName: appName,
        appIcon: appIcon,
      );
      final textX = width - plateW - footerMargin + 22;
      final double footerTextHeight =
          (footerHeading == null ? 0.0 : footerHeading.height + 4) +
          footerCount.height;
      final footerTop = footerBottom - plateH + (plateH - footerTextHeight) / 2;
      if (footerHeading != null) {
        footerHeading.paint(canvas, Offset(textX, footerTop));
      }
      footerCount.paint(
        canvas,
        Offset(
          textX,
          footerTop + (footerHeading == null ? 0.0 : footerHeading.height + 4),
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
        final safeId = item.id.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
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

  /// The share payload: the rendered PNG alone. No caption, no subject and no
  /// text field — the receiver sees the image, never the dhikr repeated under
  /// it. Share targets that require a text field receive it empty.
  static ShareParams shareParamsFor(File file) =>
      ShareParams(files: <XFile>[XFile(file.path, mimeType: 'image/png')]);

  /// Opens the system share sheet with the rendered card image only.
  static Future<bool> share({
    required AdhkarItem item,
    required AdhkarPalette palette,
    required AdhkarVariant variant,
    required String appName,
    String? title,
    String fontFamily = AdhkarStyles.arabicFontFamily,
  }) async {
    final file = await render(
      item: item,
      palette: palette,
      variant: variant,
      appName: appName,
      title: title,
      fontFamily: fontFamily,
    );
    if (file == null) return false;
    await SharePlus.instance.share(shareParamsFor(file));
    return true;
  }

  static String _arabicDigits(int value) => value.toString().replaceAllMapped(
    RegExp('[0-9]'),
    (m) => '٠١٢٣٤٥٦٧٨٩'[int.parse(m[0]!)],
  );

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
