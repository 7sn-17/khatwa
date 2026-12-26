import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/share/qr_code.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('the default palette is a dark gradient on a light quiet tile', () {
    final palette = ShareQrPalette.khatwa;
    expect(palette.background.computeLuminance(), greaterThan(0.8));
    expect(palette.gradientStart, isNot(palette.gradientEnd));
    expect(palette.gradientStart.computeLuminance(), lessThan(0.2));
    expect(palette.gradientEnd.computeLuminance(), lessThan(0.35));
  });

  testWidgets('paints the QR matrix, icon and name inside the clearing', (
    tester,
  ) async {
    const badge = 410.0;
    final boundaryKey = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: boundaryKey,
              child: const ShareQrBadge(size: badge, appName: 'خطوة'),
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
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) {
          throw StateError('no pixels');
        }
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final qr = kKhatwaShareQr;
        double luminanceAt(double logicalX, double logicalY) {
          final x = logicalX.round().clamp(0, image.width - 1).toInt();
          final y = logicalY.round().clamp(0, image.height - 1).toInt();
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
            final clearing = x >= 10 && x < 23 && y >= 10 && y < 23;
            if (finder || clearing) continue;
            final lum = luminanceAt(40 + (x + 0.5) * 10, 40 + (y + 0.5) * 10);
            if (qr.isDark(x, y)) {
              expect(lum, lessThan(0.5), reason: 'dark module ($x,$y)');
            } else {
              expect(lum, greaterThan(0.75), reason: 'light module ($x,$y)');
            }
          }
        }
        // Finder ring + centre dot sample at module centres.
        expect(luminanceAt(40 + 3.5 * 10, 40 + 0.5 * 10), lessThan(0.5));
        expect(luminanceAt(40 + 3.5 * 10, 40 + 1.5 * 10), greaterThan(0.75));
        expect(luminanceAt(40 + 3.5 * 10, 40 + 3.5 * 10), lessThan(0.5));

        // Four-module quiet zone is clean on both top corners.
        expect(luminanceAt(20, 20), greaterThan(0.9));
        expect(luminanceAt(badge - 20, 20), greaterThan(0.9));

        // The icon and app name occupy the clearing with non-background ink.
        var centerInk = 0;
        for (var y = 140; y < 270; y += 2) {
          for (var x = 140; x < 270; x += 2) {
            if (luminanceAt(x.toDouble(), y.toDouble()) < 0.75) centerInk++;
          }
        }
        expect(centerInk, greaterThan(300));

        // The gradient gives the top-left and bottom-right dark modules
        // different colours (not a flat single-colour code).
        final topLeft = bytes.sublist(
          ((45 * image.width) + 75) * 4,
          ((45 * image.width) + 75) * 4 + 3,
        );
        var foundEnd = false;
        for (var y = qr.size - 1; y >= 20 && !foundEnd; y--) {
          for (var x = qr.size - 1; x >= 20 && !foundEnd; x--) {
            final clearing = x >= 10 && x < 23 && y >= 10 && y < 23;
            final finder =
                (x < 7 && y < 7) ||
                (x >= qr.size - 7 && y < 7) ||
                (x < 7 && y >= qr.size - 7);
            if (clearing || finder || !qr.isDark(x, y)) continue;
            final px = (40 + (x + 0.5) * 10).round();
            final py = (40 + (y + 0.5) * 10).round();
            final index = (py * image.width + px) * 4;
            final bottomRight = bytes.sublist(index, index + 3);
            expect(bottomRight, isNot(equals(topLeft)));
            foundEnd = true;
          }
        }
        expect(foundEnd, isTrue);
        return true;
      } finally {
        image.dispose();
      }
    });
    expect(result, isTrue);
  });

  testWidgets('stays fixed under large text scaling and accepts a palette', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: Center(
              child: const ShareQrBadge(
                size: 220,
                appName: 'Step',
                palette: ShareQrPalette(
                  background: Color(0xFFFFFFFF),
                  gradientStart: Color(0xFF0A3A33),
                  gradientMid: Color(0xFF0E5A4F),
                  gradientEnd: Color(0xFF1E7E65),
                  nameColor: Color(0xFF0A3A33),
                  borderColor: Color(0x66C08A2E),
                  iconRing: Color(0xFFC08A2E),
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
