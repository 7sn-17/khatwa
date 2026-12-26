import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:khatwa/core/media/png_check.dart';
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

  /// Export height in pixels.
  static const double height = 1600;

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
      double y = 94;
      const ruleWidth = 160.0;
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
      y += 34;

      final title = _text(
        'مواقيت الصلاة',
        TextStyle(
          fontFamily: sans,
          fontSize: 58,
          fontWeight: FontWeight.w800,
          color: tokens.ink,
        ),
        maxWidth: width - 160,
      );
      title.paint(canvas, Offset((width - title.width) / 2, y));
      y += title.height + 16;

      final date = _text(
        data.dateLabel,
        TextStyle(
          fontFamily: sans,
          fontSize: 31,
          fontWeight: FontWeight.w500,
          color: tokens.ink.withValues(alpha: 0.82),
        ),
        maxWidth: width - 160,
        maxLines: 1,
      );
      date.paint(canvas, Offset((width - date.width) / 2, y));
      y += date.height + 8;

      final hijriLabel = data.hijriLabel?.trim();
      if (hijriLabel != null && hijriLabel.isNotEmpty) {
        final hijri = _text(
          hijriLabel,
          TextStyle(
            fontFamily: sans,
            fontSize: 29,
            fontWeight: FontWeight.w600,
            color: tokens.gold2,
          ),
          maxWidth: width - 160,
          maxLines: 1,
        );
        hijri.paint(canvas, Offset((width - hijri.width) / 2, y));
        y += hijri.height + 18;
      } else {
        y += 10;
      }

      final locationText = data.location.trim().isEmpty
          ? '—'
          : data.location.trim();
      final location = _text(
        locationText,
        TextStyle(
          fontFamily: sans,
          fontSize: 35,
          fontWeight: FontWeight.w700,
          color: tokens.ink,
        ),
        maxWidth: width - 310,
        maxLines: 2,
      );
      const pinSize = 38.0;
      const pinGap = 14.0;
      final pillHeight = math.max(location.height + 34, 78.0);
      final pillWidth = width - 150;
      final pillRect = Rect.fromCenter(
        center: Offset(width / 2, y + pillHeight / 2),
        width: pillWidth,
        height: pillHeight,
      );
      final pill = RRect.fromRectAndRadius(pillRect, const Radius.circular(30));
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
      y += pillHeight + 44;

      // The five prayer times in one calm, high-contrast panel.
      const cardLeft = 72.0;
      const cardRight = width - 72;
      const rowHeight = 124.0;
      const cardPad = 24.0;
      final cardTop = y;
      final cardHeight = rowHeight * obligatoryPrayers.length + cardPad * 2;
      final cardRect = Rect.fromLTWH(
        cardLeft,
        cardTop,
        cardRight - cardLeft,
        cardHeight,
      );
      final card = RRect.fromRectAndRadius(cardRect, const Radius.circular(40));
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
            ..strokeWidth = 2.2
            ..color = tokens.gold.withValues(alpha: 0.50),
        )
        ..drawRRect(
          RRect.fromRectAndRadius(
            cardRect.deflate(7),
            const Radius.circular(34),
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
              cardLeft + 34,
              rowTop,
              cardRight - cardLeft - 68,
              1.1,
            ),
            Paint()..color = tokens.line.withValues(alpha: 0.9),
          );
        }
        final name = _text(
          prayer.arabic,
          TextStyle(
            fontFamily: sans,
            fontSize: 38,
            fontWeight: FontWeight.w700,
            color: tokens.ink,
          ),
          maxWidth: 330,
          align: TextAlign.right,
          maxLines: 1,
        );
        name.paint(
          canvas,
          Offset(cardRight - 38 - 330, rowTop + (rowHeight - name.height) / 2),
        );
        final timeText = time == null ? '—' : formatTimeAr(time);
        final timePainter = _text(
          timeText,
          TextStyle(
            fontFamily: sans,
            fontSize: 40,
            fontWeight: FontWeight.w800,
            color: tokens.gold2,
            fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
          ),
          maxWidth: 340,
          align: TextAlign.left,
          maxLines: 1,
        );
        timePainter.paint(
          canvas,
          Offset(cardLeft + 38, rowTop + (rowHeight - timePainter.height) / 2),
        );
        // The prayer's own glyph in a soft gold disc between the time and the
        // name: Fajr dawn, Dhuhr sun, Asr afternoon sun, Maghrib sunset, Isha
        // crescent.
        final iconCenter = Offset(
          cardRight - 38 - 330 - 48,
          rowTop + rowHeight / 2,
        );
        canvas
          ..drawCircle(
            iconCenter,
            32,
            Paint()..color = tokens.gold.withValues(alpha: 0.14),
          )
          ..drawCircle(
            iconCenter,
            32,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1.4
              ..color = tokens.gold.withValues(alpha: 0.42),
          );
        _drawPrayerIcon(canvas, prayer, iconCenter, tokens.gold2);
      }

      // Footer lockup: the app mark + its name, always at the bottom.
      const footerTop = height - 180;
      canvas.drawRect(
        Rect.fromCenter(
          center: const Offset(width / 2, footerTop - 26),
          width: 190,
          height: 2,
        ),
        Paint()..color = tokens.gold.withValues(alpha: 0.45),
      );
      const iconSize = 76.0;
      final appName = _text(
        data.appName,
        TextStyle(
          fontFamily: sans,
          fontSize: 45,
          fontWeight: FontWeight.w800,
          color: tokens.ink,
        ),
        maxWidth: 400,
        align: TextAlign.right,
        maxLines: 1,
      );
      const gap = 18.0;
      final lockupWidth = iconSize + gap + appName.width;
      final left = (width - lockupWidth) / 2;
      final iconTop = footerTop + (appName.height - iconSize) / 2;
      canvas
        ..save()
        ..clipRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(left, iconTop, iconSize, iconSize),
            const Radius.circular(20),
          ),
        )
        ..drawImageRect(
          appIcon,
          Rect.fromLTWH(
            0,
            0,
            appIcon.width.toDouble(),
            appIcon.height.toDouble(),
          ),
          Rect.fromLTWH(left, iconTop, iconSize, iconSize),
          Paint(),
        )
        ..restore();
      appName.paint(canvas, Offset(left + iconSize + gap, footerTop));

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

/// Draws the five prayer marks with simple vector strokes (no font needed, so
/// the PNG stays complete offline on every device).
void _drawPrayerIcon(Canvas canvas, Prayer prayer, Offset c, Color color) {
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.8
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..color = color;
  switch (prayer) {
    case Prayer.sunrise:
    case Prayer.fajr:
      // Dawn: sun rising over the horizon.
      canvas
        ..drawLine(
          Offset(c.dx - 16, c.dy + 10),
          Offset(c.dx + 16, c.dy + 10),
          paint,
        )
        ..drawArc(
          Rect.fromCircle(center: Offset(c.dx, c.dy + 10), radius: 10),
          math.pi,
          math.pi,
          false,
          paint,
        )
        ..drawLine(Offset(c.dx, c.dy - 13), Offset(c.dx, c.dy - 7), paint)
        ..drawLine(
          Offset(c.dx - 12, c.dy - 7),
          Offset(c.dx - 8, c.dy - 2),
          paint,
        )
        ..drawLine(
          Offset(c.dx + 12, c.dy - 7),
          Offset(c.dx + 8, c.dy - 2),
          paint,
        );
    case Prayer.dhuhr:
      // Midday: full sun with eight rays.
      canvas.drawCircle(c, 9, paint);
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        canvas.drawLine(
          Offset(c.dx + math.cos(a) * 14, c.dy + math.sin(a) * 14),
          Offset(c.dx + math.cos(a) * 19, c.dy + math.sin(a) * 19),
          paint,
        );
      }
    case Prayer.asr:
      // Afternoon: sun lower with diagonal rays.
      canvas.drawCircle(Offset(c.dx - 3, c.dy - 2), 9, paint);
      for (final a in <double>[-2.4, -1.9, -1.2, -0.6, -0.1]) {
        canvas.drawLine(
          Offset(c.dx - 3 + math.cos(a) * 13, c.dy - 2 + math.sin(a) * 13),
          Offset(c.dx - 3 + math.cos(a) * 18, c.dy - 2 + math.sin(a) * 18),
          paint,
        );
      }
    case Prayer.maghrib:
      // Sunset: sun sinking below the horizon.
      canvas
        ..drawLine(
          Offset(c.dx - 16, c.dy - 5),
          Offset(c.dx + 16, c.dy - 5),
          paint,
        )
        ..drawArc(
          Rect.fromCircle(center: Offset(c.dx, c.dy - 5), radius: 10),
          0,
          math.pi,
          false,
          paint,
        )
        ..drawLine(Offset(c.dx, c.dy + 8), Offset(c.dx, c.dy + 14), paint)
        ..drawLine(
          Offset(c.dx - 12, c.dy + 2),
          Offset(c.dx - 8, c.dy + 7),
          paint,
        )
        ..drawLine(
          Offset(c.dx + 12, c.dy + 2),
          Offset(c.dx + 8, c.dy + 7),
          paint,
        );
    case Prayer.isha:
      // Night: crescent moon and one small star.
      final moon = Path()
        ..moveTo(c.dx + 3, c.dy - 15)
        ..cubicTo(
          c.dx - 13,
          c.dy - 12,
          c.dx - 17,
          c.dy + 7,
          c.dx - 4,
          c.dy + 14,
        )
        ..cubicTo(c.dx - 10, c.dy + 6, c.dx - 8, c.dy - 7, c.dx + 3, c.dy - 15)
        ..close();
      canvas
        ..drawPath(moon, paint)
        ..drawCircle(
          Offset(c.dx + 10, c.dy - 7),
          2.1,
          paint..style = PaintingStyle.fill,
        )
        ..drawCircle(Offset(c.dx + 15, c.dy + 3), 1.6, paint);
  }
}
