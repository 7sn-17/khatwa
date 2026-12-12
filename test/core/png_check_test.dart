import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/media/png_check.dart';

/// A byte sequence with the PNG signature at the front and `IEND` at the end —
/// the two markers [isCompletePng] checks. The body is filler, so it is not a
/// decodable image; it only exercises the markers.
Uint8List _png(int bodyLength) =>
    Uint8List(kPngSignature.length + bodyLength + kPngEnd.length)
      ..setRange(0, kPngSignature.length, kPngSignature)
      ..setRange(
        kPngSignature.length + bodyLength,
        kPngSignature.length + bodyLength + kPngEnd.length,
        kPngEnd,
      );

void main() {
  group('isCompletePng', () {
    test('accepts a file with the signature and the IEND tail', () {
      expect(isCompletePng(_png(8)), isTrue);
      expect(isCompletePng(_png(0)), isTrue);
      expect(isCompletePng(_png(4096)), isTrue);
    });

    test('rejects a file cut short (a partial capture or download)', () {
      final whole = _png(8);
      // Dropping the IEND chunk is exactly what a truncated encode looks like.
      final truncated = whole.sublist(0, whole.length - kPngEnd.length);
      expect(isCompletePng(truncated), isFalse);
    });

    test('rejects something that is not a PNG at all', () {
      expect(
        isCompletePng(Uint8List.fromList(List<int>.filled(64, 0x41))),
        isFalse,
      );
    });

    test('rejects a stub too short to hold both markers', () {
      expect(isCompletePng(kPngSignature), isFalse);
      expect(isCompletePng(const <int>[]), isFalse);
    });

    test('rejects a valid tail behind a different header', () {
      final bytes = _png(8);
      bytes[0] = 0x00;
      expect(isCompletePng(bytes), isFalse);
    });
  });
}
