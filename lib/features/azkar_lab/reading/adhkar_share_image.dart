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
/// reading list: it is always complete, never clipped by the viewport. The
/// category title sits big and bold at the top with the repetition count under
/// it, the dhikr fills the centre, and the unified app QR badge sits at the
/// bottom-right with colours that follow the member's light/dark mode.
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
    final athkari = AdhkarStyles.isAthkariDefault(fontFamily);
    final textStyle = TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: AdhkarStyles.arabicFallback,
      fontSize: 46,
      height: athkari ? 1.6 : 1.7,
      fontWeight: athkari ? FontWeight.w400 : FontWeight.w500,
      color: palette.textPrimary,
    );
    final text = TextPainter(
      text: TextSpan(text: item.text, style: textStyle),
      textDirection: TextDirection.rtl,
      textAlign: AdhkarStyles.alignmentFor(fontFamily),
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
                fontSize: athkari
                    ? AdhkarStyles.prefixSizeFor(20, fontFamily) * 46 / 20
                    : 29.0,
                height: athkari ? null : 1.5,
                fontWeight: athkari ? FontWeight.w400 : FontWeight.w500,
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
                fontSize: athkari
                    ? AdhkarStyles.noteSizeFor(20, fontFamily) * 46 / 20
                    : 25.0,
                height: 1.55,
                color: palette.textMuted.withValues(alpha: 0.86),
              ),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
          )..layout(maxWidth: width - padding * 2));

    // Header: the category title big and bold, then the repetition count,
    // both centred at the top of the card.
    final headingText = title?.trim() ?? '';
    final heading = headingText.isEmpty || headingText == appName.trim()
        ? null
        : (TextPainter(
            text: TextSpan(
              text: headingText,
              style: TextStyle(
                fontFamily: 'IBM Plex Sans Arabic',
                fontSize: 44,
                fontWeight: FontWeight.w800,
                height: 1.25,
                color: palette.textPrimary,
              ),
            ),
            textDirection: TextDirection.rtl,
            textAlign: TextAlign.center,
            maxLines: 2,
            ellipsis: '…',
          )..layout(maxWidth: width - padding * 2));
    final countText = item.repeat == 1
        ? 'تُقال مرة واحدة'
        : 'تُقال ${_arabicDigits(item.repeat)} مرات';
    final subtitle = TextPainter(
      text: TextSpan(
        text: countText,
        style: TextStyle(
          fontFamily: 'IBM Plex Sans Arabic',
          fontSize: 28,
          fontWeight: FontWeight.w600,
          height: 1.3,
          color: palette.softGold,
        ),
      ),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: width - padding * 2);

    const topInset = 58.0;
    const headerGap = 8.0;
    final headerHeight =
        (heading == null ? 0.0 : heading.height + headerGap) + subtitle.height;
    final bodyTop = topInset + headerHeight + 36;
    const qrMargin = 36.0;
    const qrSize = 118.0;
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
      680,
      bodyTop + block + footerGap + landscapeHeight,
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
      // the words and the badge stay clear.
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

      // Header: category title and repetition count at the top.
      var headerY = topInset;
      if (heading != null) {
        heading.paint(canvas, Offset((width - heading.width) / 2, headerY));
        headerY += heading.height + headerGap;
      }
      subtitle.paint(canvas, Offset((width - subtitle.width) / 2, headerY));

      // The dhikr itself: the body area is measured from the header to the
      // artwork band, so the gaps are proportional to the actual text.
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

      // Bottom-right corner: the unified QR badge, light/dark aware.
      final darkCard = palette.card.computeLuminance() < 0.5;
      paintShareQrBadge(
        canvas,
        rect: Rect.fromLTWH(
          width - qrMargin - qrSize,
          height - 34 - qrSize,
          qrSize,
          qrSize,
        ),
        appIcon: appIcon,
        palette: ShareQrPalette.of(
          darkCard ? Brightness.dark : Brightness.light,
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
