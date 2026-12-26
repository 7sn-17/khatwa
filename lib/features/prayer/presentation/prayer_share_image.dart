import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:khatwa/core/theme/app_theme.dart';
import 'package:khatwa/core/theme/design_tokens.dart';
import 'package:khatwa/features/prayer/data/calc.dart';
import 'package:khatwa/features/prayer/presentation/prayer_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// The facts one shared prayer-times image draws.
///
/// Presentation-only: the caller maps the controller's today into it, so the
/// renderer never touches persistence or the network.
class PrayerShareData {
  /// Creates the share facts.
  const PrayerShareData({
    required this.dateLabel,
    required this.location,
    required this.times,
    required this.appName,
    this.hijriLabel,
  });

  /// Today's Gregorian date, already localised for the member.
  final String dateLabel;

  /// Today's Umm al-Qura Hijri date (or the tabular fallback), if available.
  final String? hijriLabel;

  /// The member's city/location label.
  final String location;

  /// The five obligatory prayer times for today (12-hour labels are applied by
  /// the renderer via [formatTimeAr]).
  final Map<Prayer, DateTime> times;

  /// The app's own name, e.g. «خطوة».
  final String appName;
}

/// Paints and shares today's prayer times as a complete, offline PNG.
///
/// Drawn with a `PictureRecorder` instead of capturing a screen: the export is
/// always whole (never clipped by the viewport), high resolution (1080px wide)
/// and independent of the current theme. Every export is verified as a
/// complete PNG before it can reach the share sheet; a failure returns null and
/// the UI says one honest sentence instead of sharing a partial file.
abstract final class PrayerTimesShare {
  const PrayerTimesShare._();

  /// Export width in pixels.
  static const double width = 1080;

  /// Export height in pixels — compact, with no dead space under the card.
  static const double height = 1280;

  /// Renders the artwork to a complete PNG file, or null on any failure.
  static Future<File?> render({
    required PrayerShareData data,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final bytes = await renderPng(data);
    if (bytes == null) return null;
    try {
      final base = await (directoryProvider ?? getTemporaryDirectory)();
      final dir = Directory('${base.path}/share');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final file = File('${dir.path}/khatwa-prayer-times.png');
      await file.writeAsBytes(bytes, flush: true);
      final readBack = await file.readAsBytes();
      if (!isCompletePng(readBack)) return null;
      return file;
    } on Object {
      return null;
    }
  }

  /// Renders the artwork and returns its verified PNG bytes, or null.
  static Future<Uint8List?> renderPng(PrayerShareData data) async {
    const tokens = KhatwaTokens.dark;
    ui.Image? icon;
    try {
      final appIcon = await _appIcon();
      icon = appIcon;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      const rect = Rect.fromLTWH(0, 0, width, height);

      // Brand emerald ground with a quiet gold ornament language.
      canvas
        ..drawRect(
          rect,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[tokens.hero, tokens.bg, tokens.bg],
              stops: const <double>[0, 0.56, 1],
            ).createShader(rect),
        )
        ..drawCircle(
          const Offset(width + 60, 110),
          340,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 38
            ..color = tokens.gold.withValues(alpha: 0.10),
        )
        ..drawCircle(
          const Offset(-80, height - 90),
          300,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 34
            ..color = tokens.gold.withValues(alpha: 0.08),
        );

      const sans = AppTheme.fontFamily;
      double y = 56;
      const ruleWidth = 150.0;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: Offset(width / 2, y),
            width: ruleWidth,
            height: 3,
          ),
          const Radius.circular(2),
        ),
        Paint()..color = tokens.gold2.withValues(alpha: 0.9),
      );
      y += 28;

      final title = _text(
        'مواقيت الصلاة',
        TextStyle(
          fontFamily: sans,
          fontSize: 54,
          fontWeight: FontWeight.w800,
          color: tokens.ink,
        ),
        maxWidth: width - 160,
      );
      title.paint(canvas, Offset((width - title.width) / 2, y));
      y += title.height + 12;

      final date = _text(
        data.dateLabel,
        TextStyle(
          fontFamily: sans,
          fontSize: 29,
          fontWeight: FontWeight.w500,
          color: tokens.ink.withValues(alpha: 0.82),
        ),
        maxWidth: width - 160,
        maxLines: 1,
      );
      date.paint(canvas, Offset((width - date.width) / 2, y));
      y += date.height + 6;

      final hijriLabel = data.hijriLabel?.trim();
      if (hijriLabel != null && hijriLabel.isNotEmpty) {
        final hijri = _text(
          hijriLabel,
          TextStyle(
            fontFamily: sans,
            fontSize: 27,
            fontWeight: FontWeight.w600,
            color: tokens.gold2,
          ),
          maxWidth: width - 160,
          maxLines: 1,
        );
        hijri.paint(canvas, Offset((width - hijri.width) / 2, y));
        y += hijri.height + 14;
      } else {
        y += 8;
      }

      final locationText = data.location.trim().isEmpty
          ? '—'
          : data.location.trim();
      final location = _text(
        locationText,
        TextStyle(
          fontFamily: sans,
          fontSize: 33,
          fontWeight: FontWeight.w700,
          color: tokens.ink,
        ),
        maxWidth: width - 310,
        maxLines: 1,
      );
      const pinSize = 36.0;
      const pinGap = 12.0;
      final pillHeight = math.max<double>(location.height + 28, 68);
      const pillWidth = width - 180;
      final pillRect = Rect.fromCenter(
        center: Offset(width / 2, y + pillHeight / 2),
        width: pillWidth,
        height: pillHeight,
      );
      final pill = RRect.fromRectAndRadius(pillRect, const Radius.circular(28));
      canvas
        ..drawRRect(
          pill,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                tokens.card.withValues(alpha: 0.86),
                tokens.bg.withValues(alpha: 0.74),
              ],
            ).createShader(pillRect),
        )
        ..drawRRect(
          pill,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = tokens.gold.withValues(alpha: 0.55),
        );
      final locContentWidth = pinSize + pinGap + location.width;
      final locLeft = (width - locContentWidth) / 2;
      _drawLocationPin(
        canvas,
        Offset(locLeft + pinSize / 2, y + pillHeight / 2),
        pinSize,
        tokens.gold2,
      );
      location.paint(
        canvas,
        Offset(
          locLeft + pinSize + pinGap,
          y + (pillHeight - location.height) / 2,
        ),
      );
      y += pillHeight + 28;

      // The five prayer times in one compact, high-contrast panel: the time
      // on the left and the prayer name flush to the right edge, with no
      // icon discs crowding the row.
      const cardLeft = 92.0;
      const cardRight = width - 92;
      const rowHeight = 104.0;
      const cardPad = 18.0;
      final cardTop = y;
      final cardHeight = rowHeight * obligatoryPrayers.length + cardPad * 2;
      final cardRect = Rect.fromLTWH(
        cardLeft,
        cardTop,
        cardRight - cardLeft,
        cardHeight,
      );
      final card = RRect.fromRectAndRadius(cardRect, const Radius.circular(34));
      canvas
        ..drawRRect(
          card,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                tokens.card.withValues(alpha: 0.98),
                tokens.bg.withValues(alpha: 0.94),
              ],
            ).createShader(cardRect),
        )
        ..drawRRect(
          card,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0
            ..color = tokens.gold.withValues(alpha: 0.50),
        )
        ..drawRRect(
          RRect.fromRectAndRadius(
            cardRect.deflate(6),
            const Radius.circular(29),
          ),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = tokens.gold.withValues(alpha: 0.18),
        );

      for (var i = 0; i < obligatoryPrayers.length; i++) {
        final prayer = obligatoryPrayers[i];
        final time = data.times[prayer];
        final rowTop = cardTop + cardPad + i * rowHeight;
        if (i > 0) {
          canvas.drawRect(
            Rect.fromLTWH(
              cardLeft + 28,
              rowTop,
              cardRight - cardLeft - 56,
              1.0,
            ),
            Paint()..color = tokens.line.withValues(alpha: 0.9),
          );
        }
        final name = _text(
          prayer.arabic,
          TextStyle(
            fontFamily: sans,
            fontSize: 36,
            fontWeight: FontWeight.w700,
            color: tokens.ink,
          ),
          maxWidth: 300,
          align: TextAlign.right,
          maxLines: 1,
        );
        name.paint(
          canvas,
          Offset(
            cardRight - 30 - name.width,
            rowTop + (rowHeight - name.height) / 2,
          ),
        );
        final timeText = time == null ? '—' : formatTimeAr(time);
        final timePainter = _text(
          timeText,
          TextStyle(
            fontFamily: sans,
            fontSize: 38,
            fontWeight: FontWeight.w800,
            color: tokens.gold2,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
          maxWidth: 300,
          align: TextAlign.left,
          maxLines: 1,
        );
        timePainter.paint(
          canvas,
          Offset(cardLeft + 30, rowTop + (rowHeight - timePainter.height) / 2),
        );
      }

      // Footer: one unified QR badge, compact and centred under the card.
      const qrSize = 190.0;
      final qrTop = height - qrSize - 26;
      final qrRect = Rect.fromLTWH((width - qrSize) / 2, qrTop, qrSize, qrSize);
      canvas.drawRect(
        Rect.fromCenter(
          center: Offset(width / 2, qrRect.top - 22),
          width: 170,
          height: 2,
        ),
        Paint()..color = tokens.gold.withValues(alpha: 0.45),
      );
      paintShareQrBadge(
        canvas,
        rect: qrRect,
        appName: data.appName,
        appIcon: appIcon,
        palette: ShareQrPalette.dark,
      );

      final image = await recorder.endRecording().toImage(
        width.round(),
        height.round(),
      );
      try {
        if (image.width != width.round() || image.height != height.round()) {
          return null;
        }
        final dataBytes = await image.toByteData(
          format: ui.ImageByteFormat.png,
        );
        if (dataBytes == null) return null;
        final bytes = dataBytes.buffer.asUint8List(
          dataBytes.offsetInBytes,
          dataBytes.lengthInBytes,
        );
        if (!isCompletePng(bytes)) return null;
        return bytes;
      } finally {
        image.dispose();
      }
    } on Object {
      return null;
    } finally {
      icon?.dispose();
    }
  }

  /// The image-only share payload: no caption, subject or text.
  static ShareParams shareParamsFor(File file) =>
      ShareParams(files: <XFile>[XFile(file.path, mimeType: 'image/png')]);

  /// Renders and shares the image, returning false on any failure.
  static Future<bool> share({
    required PrayerShareData data,
    Future<Directory> Function()? directoryProvider,
  }) async {
    final file = await render(data: data, directoryProvider: directoryProvider);
    if (file == null) return false;
    try {
      final bytes = await file.readAsBytes();
      if (!isCompletePng(bytes)) return false;
      await SharePlus.instance.share(shareParamsFor(file));
      return true;
    } on Object {
      return false;
    }
  }

  static TextPainter _text(
    String text,
    TextStyle style, {
    required double maxWidth,
    TextAlign align = TextAlign.center,
    int? maxLines,
  }) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.rtl,
    textAlign: align,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: maxWidth);

  static Future<ui.Image> _appIcon() async {
    final data = await rootBundle.load('assets/icon/app_icon.png');
    final codec = await ui.instantiateImageCodec(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }
}

/// Draws a small location pin outline (the location pill's mark).
void _drawLocationPin(Canvas canvas, Offset center, double size, Color color) {
  final scale = size / 38.0;
  final cx = center.dx;
  final cy = center.dy;
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3.0 * scale
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color;
  final path = Path()
    ..moveTo(cx, cy + 15 * scale)
    ..cubicTo(
      cx - 12 * scale,
      cy + 2 * scale,
      cx - 12 * scale,
      cy - 14 * scale,
      cx,
      cy - 15 * scale,
    )
    ..cubicTo(
      cx + 12 * scale,
      cy - 14 * scale,
      cx + 12 * scale,
      cy + 2 * scale,
      cx,
      cy + 15 * scale,
    )
    ..close();
  canvas
    ..drawPath(path, paint)
    ..drawCircle(Offset(cx, cy - 4 * scale), 4.6 * scale, paint);
}
