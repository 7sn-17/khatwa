import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/ui/widgets/image_cropper.dart';
import 'package:material_ui/material_ui.dart';

/// A camera-ish photo: 2000×1000 (a wide landscape shot).
const Size _wide = Size(2000, 1000);

/// A portrait shot.
const Size _tall = Size(1000, 2000);

/// The square crop window the editor sizes to the screen.
const double _window = 300;

void main() {
  group('CropGeometry', () {
    test('a wide photo starts as the biggest centred square it has', () {
      final geometry = CropGeometry.initial(_wide, _window);
      final rect = geometry.sourceRect(_wide, _window);

      // 1000px wide (the shorter side) × 1000px tall, centred horizontally.
      expect(rect.left, closeTo(500, 0.001));
      expect(rect.top, closeTo(0, 0.001));
      expect(rect.width, closeTo(1000, 0.001));
      expect(rect.height, closeTo(1000, 0.001));
    });

    test('a portrait photo starts as its own centred square', () {
      final rect = CropGeometry.initial(
        _tall,
        _window,
      ).sourceRect(_tall, _window);

      expect(rect.left, closeTo(0, 0.001));
      expect(rect.top, closeTo(500, 0.001));
      expect(rect.width, closeTo(1000, 0.001));
      expect(rect.height, closeTo(1000, 0.001));
    });

    test('zoom takes a smaller square, still centred', () {
      final start = CropGeometry.initial(_wide, _window);
      final zoomed = start.follow(
        start.centre,
        start.centre,
        2,
        _wide,
        _window,
      );
      final rect = zoomed.sourceRect(_wide, _window);

      expect(rect.width, closeTo(500, 0.001));
      expect(rect.height, closeTo(500, 0.001));
      expect(rect.center.dx, closeTo(1000, 0.001));
      expect(rect.center.dy, closeTo(500, 0.001));
    });

    test('panning far can never leave the photo', () {
      final start = CropGeometry.initial(_wide, _window);
      final panned = start.follow(
        start.centre,
        start.centre + const Offset(5000, 5000),
        1,
        _wide,
        _window,
      );
      final rect = panned.sourceRect(_wide, _window);

      expect(rect.left, greaterThanOrEqualTo(-0.001));
      expect(rect.top, greaterThanOrEqualTo(-0.001));
      expect(rect.right, lessThanOrEqualTo(_wide.width + 0.001));
      expect(rect.bottom, lessThanOrEqualTo(_wide.height + 0.001));
      // Panning to the edge still fills the window — never a blank corner.
      expect(rect.width, closeTo(1000, 0.001));
      expect(rect.height, closeTo(1000, 0.001));
    });

    test('a quarter turn keeps an axis-aligned square inside the photo', () {
      final turned = CropGeometry.initial(
        _wide,
        _window,
      ).turned(1).clamped(_wide, _window);
      final rect = turned.sourceRect(_wide, _window);

      expect(rect.width, closeTo(rect.height, 0.001));
      expect(rect.left, greaterThanOrEqualTo(-0.001));
      expect(rect.top, greaterThanOrEqualTo(-0.001));
      expect(rect.right, lessThanOrEqualTo(_wide.width + 0.001));
      expect(rect.bottom, lessThanOrEqualTo(_wide.height + 0.001));
    });

    test('the floor zoom is what makes the shorter side fill the window', () {
      expect(
        CropGeometry.minScale(_wide, _window),
        closeTo(_window / 1000, 0.000001),
      );
      expect(
        CropGeometry.minScale(const Size(1000, 1000), _window),
        closeTo(_window / 1000, 0.000001),
      );
    });
  });
}
