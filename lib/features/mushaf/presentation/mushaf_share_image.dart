import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Renders the printed page **as the reader lays it out** into a shareable PNG.
///
/// [key] is the page's own boundary — the paper, the surah band, the
/// basmala and the lines in the QCF script, and deliberately **not** the
/// floating selection bar, which is a sibling. Nothing is re-drawn: the shared
/// image is the page the member is looking at, at print resolution, day or
/// night.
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
}) async {
  final boundary = key.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary) return null;
  ui.Image? image;
  try {
    image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    // A truncated encode would be shared as a half picture; check the whole
    // file before it is written.
    if (!isCompletePng(bytes)) return null;
    final directory = await _shareDirectory();
    final target = File('${directory.path}/khatwa-page-$page.png');
    await target.writeAsBytes(bytes, flush: true);
    return target;
  } on Object {
    return null;
  } finally {
    image?.dispose();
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
