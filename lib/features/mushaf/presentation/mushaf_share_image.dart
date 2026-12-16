import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:khatwa/core/media/png_check.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// The paper the printed page is composited onto when it is shared.
///
/// The published page images paint their own ground with a **transparent**
/// palette entry, so the raw PNG has no background at all. A chat app then
/// shows whatever happens to be behind it — and on a dark theme the dark ink
/// disappears into it. Flattening the page onto its paper is what makes the
/// shared image legible anywhere, exactly like the printed page.
const Color kMushafPagePaper = Color(0xFFFFFFFF);

/// Renders the stored [page] onto [kMushafPagePaper] and returns an opaque PNG.
///
/// Same pixels, same resolution, same page: only the transparent ground is
/// filled in. Nothing is re-drawn and no text is added, so the shared image is
/// the printed page itself — never a screenshot of the reader with its chrome
/// or the night filter.
///
/// Returns **null** when the page cannot be decoded or the encode does not come
/// back whole. It never hands the raw file back as a fallback: that file has no
/// background on purpose, and sharing it is exactly the invisible-ink image the
/// caller must avoid. A null answer means "throw this copy away and fetch a
/// fresh one", which is what the reader does before it gives up.
Future<File?> renderMushafPageForSharing(File page) async {
  ui.Image? source;
  ui.Image? flattened;
  try {
    final codec = await ui.instantiateImageCodec(await page.readAsBytes());
    final frame = await codec.getNextFrame();
    final image = frame.image;
    source = image;
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final width = image.width.toDouble();
    final height = image.height.toDouble();
    canvas
      ..drawRect(
        ui.Rect.fromLTWH(0, 0, width, height),
        ui.Paint()..color = kMushafPagePaper,
      )
      ..drawImage(image, Offset.zero, ui.Paint());
    flattened = await recorder.endRecording().toImage(
      image.width,
      image.height,
    );
    final data = await flattened.toByteData(format: ui.ImageByteFormat.png);
    if (data == null) return null;
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    // A truncated encode would be shared as a half picture; check the whole
    // file before it is written.
    if (!isCompletePng(bytes)) return null;
    final directory = await _shareDirectory(page);
    final name = page.uri.pathSegments.isEmpty
        ? 'page.png'
        : page.uri.pathSegments.last;
    final target = File('${directory.path}/khatwa-$name');
    await target.writeAsBytes(bytes, flush: true);
    return target;
  } on Object {
    return null;
  } finally {
    source?.dispose();
    flattened?.dispose();
  }
}

/// Renders the printed page **as the reader lays it out** into a shareable PNG.
///
/// [key] is the page's own boundary — the paper, the surah band, the
/// basmala and the lines in the QCF script, and deliberately **not** the
/// floating selection bar, which is a sibling. Nothing is re-drawn: the shared
/// image is the page the member is looking at, at print resolution, day or
/// night.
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
    if (!isCompletePng(bytes)) return null;
    final directory = await _shareDirectoryFor(page);
    final target = File('${directory.path}/khatwa-page-$page.png');
    await target.writeAsBytes(bytes, flush: true);
    return target;
  } on Object {
    return null;
  } finally {
    image?.dispose();
  }
}

/// The share folder for a page number (the file has no page to sit beside).
Future<Directory> _shareDirectoryFor(int page) async {
  try {
    final temp = await getTemporaryDirectory();
    final directory = Directory('${temp.path}/share');
    if (!directory.existsSync()) directory.createSync(recursive: true);
    return directory;
  } on Object {
    return Directory.systemTemp;
  }
}

/// A throw-away folder for the composited copy.
/// The composited PNG is a share artefact, not part of the mushaf store: it
/// lives in the OS temporary directory (and falls back beside the page when
/// the platform will not hand one out, so the share always has a file).
Future<Directory> _shareDirectory(File page) async {
  try {
    final temp = await getTemporaryDirectory();
    final directory = Directory('${temp.path}/share');
    if (!directory.existsSync()) directory.createSync(recursive: true);
    return directory;
  } on Object {
    return page.parent;
  }
}
