import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Renders the printed page **as the reader lays it out** into a shareable PNG.
///
/// [key] is the page's own boundary — the paper, the surah band, the
/// basmala and the lines in the QCF script, and deliberately **not** the
/// floating selection bar, which is a sibling. Nothing is re-drawn: the shared
/// image is the page the member is looking at, at print resolution, day or
/// night. A compact paper footer below the page carries the unified QR badge
/// (app icon, name and `https://7sn-17.github.io`); the page itself is never
/// overlaid, clipped or reflowed.
///
/// It replaces the retired path that composited a downloaded page image onto
/// paper: there are no page images any more, and a screenshot of the whole
/// screen would carry the chrome and the overlays with it.
///
/// Returns null when there is nothing to capture or the encode does not come
/// back whole; the caller says so honestly rather than sharing half a picture.
Future<File?> renderPageForSharing(
  GlobalKey key, {
  required int page,
  double pixelRatio = 3,
  String appName = AppConstants.appNameAr,
  Future<Directory> Function()? directoryProvider,
}) async {
  final boundary = key.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary) return null;
  ui.Image? pageImage;
  ui.Image? icon;
  ui.Image? composed;
  try {
    final page = await boundary.toImage(pixelRatio: pixelRatio);
    pageImage = page;
    final width = page.width;
    final pageHeight = page.height;
    if (width <= 0 || pageHeight <= 0) return null;

    // One unified QR badge in a paper footer below the untouched page.
    final qrSize = math.min<double>(
      width * 0.55,
      math.max<double>(180, width * 0.24),
    );
    final footerHeight = qrSize + 44;
    final totalHeight = pageHeight + footerHeight.round();
    icon = await _loadAppIcon();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final footerTop = pageHeight.toDouble();
    const paper = Color(0xFFFBF7EE);
    const rule = Color(0x338A6A2F);
    canvas
      ..drawRect(
        Rect.fromLTWH(0, 0, width.toDouble(), totalHeight.toDouble()),
        Paint()..color = paper,
      )
      ..drawImage(page, Offset.zero, Paint())
      ..drawRect(
        Rect.fromLTWH(0, footerTop, width.toDouble(), footerHeight),
        Paint()..color = paper,
      )
      ..drawRect(
        Rect.fromLTWH(0, footerTop, width.toDouble(), 3),
        Paint()..color = rule,
      );
    final qrRect = Rect.fromLTWH(
      (width - qrSize) / 2,
      footerTop + (footerHeight - qrSize) / 2,
      qrSize,
      qrSize,
    );
    paintShareQrBadge(canvas, rect: qrRect, appName: appName, appIcon: icon);
    final composedImage = await recorder.endRecording().toImage(
      width,
      totalHeight,
    );
    composed = composedImage;
    if (composedImage.width != width || composedImage.height != totalHeight) {
      return null;
    }
    final data = await composedImage.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    // A truncated encode would be shared as a half picture; check the whole
    // file before it is written.
    if (!isCompletePng(bytes)) return null;
    final directory = directoryProvider == null
        ? await _shareDirectory()
        : await directoryProvider();
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final target = File('${directory.path}/khatwa-page-$page.png');
    await target.writeAsBytes(bytes, flush: true);
    return target;
  } on Object {
    return null;
  } finally {
    composed?.dispose();
    pageImage?.dispose();
    icon?.dispose();
  }
}

/// Loads the app mark for the QR centre; null if the asset cannot be decoded
/// and the badge still renders its QR, name and ring.
Future<ui.Image?> _loadAppIcon() async {
  try {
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
  } on Object {
    return null;
  }
}

/// A throw-away folder for the shared copy.
///
/// It is a share artefact, not part of the mushaf store: it lives in the OS
/// temporary directory and falls back to the system's own temp folder, so the
/// share always has a file.
Future<Directory> _shareDirectory() async {
  try {
    final temp = await getTemporaryDirectory();
    final directory = Directory('${temp.path}/share');
    if (!directory.existsSync()) directory.createSync(recursive: true);
    return directory;
  } on Object {
    return Directory.systemTemp;
  }
}
