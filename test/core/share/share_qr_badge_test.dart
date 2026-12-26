import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/share/qr_code.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the default palette uses dark-mode emerald on a light ground', () {
    const palette = ShareQrPalette.khatwa;
    expect(palette.background.computeLuminance(), greaterThan(0.8));
    expect(palette.finder.computeLuminance(), lessThan(0.1));
    expect(palette.gradientStart, isNot(palette.gradientEnd));
    expect(palette.gradientStart, ShareQrPalette.dark.gradientStart);
    expect(
      palette.gradientStart.computeLuminance(),
      greaterThan(palette.gradientEnd.computeLuminance()),
    );
    expect(palette.gradientEnd.computeLuminance(), lessThan(0.2));
  });

  test('the dark palette uses bright modules on a dark ground', () {
    const palette = ShareQrPalette.dark;
    expect(palette.background.computeLuminance(), lessThan(0.1));
    expect(palette.finder.computeLuminance(), greaterThan(0.7));
    expect(palette.gradientStart, isNot(palette.gradientEnd));
    expect(
      palette.gradientEnd.computeLuminance(),
      greaterThan(palette.gradientStart.computeLuminance()),
    );
  });

  testWidgets('paints the 29×29 matrix, finders and gradient', (tester) async {
    const badge = 330.0;
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: const ShareQrBadge(size: badge),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(ShareQrBadge), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    final result = await tester.runAsync(() async {
      final boundary =
          boundaryKey.currentContext!.findRenderObject()!
              as RenderRepaintBoundary;
      final image = await boundary.toImage(pixelRatio: 1);
      try {
        final data = await image.toByteData();
        if (data == null) {
          throw StateError('no pixels');
        }
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final qr = kKhatwaShareQr;
        double luminanceAt(double logicalX, double logicalY) {
          final x = logicalX.round().clamp(0, image.width - 1);
          final y = logicalY.round().clamp(0, image.height - 1);
          final index = (y * image.width + x) * 4;
          return (0.2126 * bytes[index] +
                  0.7152 * bytes[index + 1] +
                  0.0722 * bytes[index + 2]) /
              255;
        }

        // Sample module centres for every non-finder, non-clearing module.
        for (var y = 0; y < qr.size; y++) {
          for (var x = 0; x < qr.size; x++) {
            final finder =
                (x < 7 && y < 7) ||
                (x >= qr.size - 7 && y < 7) ||
                (x < 7 && y >= qr.size - 7);
            final clearing = x >= 11 && x < 18 && y >= 11 && y < 18;
            if (finder || clearing) continue;
            final lum = luminanceAt(20 + (x + 0.5) * 10, 20 + (y + 0.5) * 10);
            if (qr.isDark(x, y)) {
              expect(lum, lessThan(0.62), reason: 'dark module ($x,$y)');
            } else {
              expect(lum, greaterThan(0.75), reason: 'light module ($x,$y)');
            }
          }
        }
        // Finder ring + centre dot sample at module centres.
        expect(luminanceAt(55, 25), lessThan(0.5));
        expect(luminanceAt(55, 35), greaterThan(0.75));
        expect(luminanceAt(55, 55), lessThan(0.5));

        // Two-module quiet zone is clean on both top corners.
        expect(luminanceAt(10, 10), greaterThan(0.9));
        expect(luminanceAt(badge - 10, 10), greaterThan(0.9));

        // The vertical gradient gives top and bottom dark modules different
        // colours (not a flat single-colour code).
        List<int>? topColor;
        List<int>? bottomColor;
        for (var y = 0; y < qr.size && topColor == null; y++) {
          for (var x = 0; x < qr.size && topColor == null; x++) {
            final finder =
                (x < 7 && y < 7) ||
                (x >= qr.size - 7 && y < 7) ||
                (x < 7 && y >= qr.size - 7);
            final clearing = x >= 11 && x < 18 && y >= 11 && y < 18;
            if (finder || clearing || !qr.isDark(x, y)) continue;
            final px = (20 + (x + 0.5) * 10).round();
            final py = (20 + (y + 0.5) * 10).round();
            final index = (py * image.width + px) * 4;
            topColor = bytes.sublist(index, index + 3);
          }
        }
        for (var y = qr.size - 1; y >= 0 && bottomColor == null; y--) {
          for (var x = qr.size - 1; x >= 0 && bottomColor == null; x--) {
            final finder =
                (x < 7 && y < 7) ||
                (x >= qr.size - 7 && y < 7) ||
                (x < 7 && y >= qr.size - 7);
            final clearing = x >= 11 && x < 18 && y >= 11 && y < 18;
            if (finder || clearing || !qr.isDark(x, y)) continue;
            final px = (20 + (x + 0.5) * 10).round();
            final py = (20 + (y + 0.5) * 10).round();
            final index = (py * image.width + px) * 4;
            bottomColor = bytes.sublist(index, index + 3);
          }
        }
        expect(topColor, isNotNull);
        expect(bottomColor, isNotNull);
        expect(bottomColor, isNot(equals(topColor)));
        return true;
      } finally {
        image.dispose();
      }
    });
    expect(result, isTrue);
  });

  testWidgets('paints the large icon inside the compact clearing', (
    tester,
  ) async {
    final result = await tester.runAsync(() async {
      final iconRecorder = ui.PictureRecorder();
      Canvas(iconRecorder).drawRect(
        const Rect.fromLTWH(0, 0, 8, 8),
        Paint()..color = const Color(0xFF0B5E45),
      );
      final icon = await iconRecorder.endRecording().toImage(8, 8);
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      const badge = 330.0;
      paintShareQrBadge(
        canvas,
        rect: const Rect.fromLTWH(0, 0, badge, badge),
        palette: ShareQrPalette.khatwa,
        appIcon: icon,
      );
      final image = await recorder.endRecording().toImage(330, 330);
      try {
        final data = await image.toByteData();
        if (data == null) {
          throw StateError('no pixels');
        }
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        double luminanceAt(int x, int y) {
          final index = (y * image.width + x) * 4;
          return (0.2126 * bytes[index] +
                  0.7152 * bytes[index + 1] +
                  0.0722 * bytes[index + 2]) /
              255;
        }

        // The synthetic solid icon fills the clearing almost edge to edge.
        for (var x = 135; x <= 195; x++) {
          expect(
            luminanceAt(x, 165),
            lessThan(0.4),
            reason: 'icon should fill row at x=$x',
          );
        }
        for (var y = 135; y <= 195; y++) {
          expect(
            luminanceAt(165, y),
            lessThan(0.4),
            reason: 'icon should fill column at y=$y',
          );
        }
        // A thin white halo remains between the icon and the clearing edge.
        expect(luminanceAt(130, 165), greaterThan(0.75));
        expect(luminanceAt(199, 165), greaterThan(0.75));
        expect(luminanceAt(165, 130), greaterThan(0.75));
        expect(luminanceAt(165, 199), greaterThan(0.75));
        return true;
      } finally {
        icon.dispose();
        image.dispose();
      }
    });
    expect(result, isTrue);
  });

  testWidgets('stays fixed under large text scaling and accepts a palette', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Center(
              child: ShareQrBadge(
                size: 220,
                palette: ShareQrPalette(
                  background: Color(0xFFFDFBF7),
                  finder: Color(0xFF0A1A15),
                  gradientStart: Color(0xFF05251D),
                  gradientMid: Color(0xFF0D6B50),
                  gradientEnd: Color(0xFF1A9A76),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(ShareQrBadge)), const Size(220, 220));
  });
}
