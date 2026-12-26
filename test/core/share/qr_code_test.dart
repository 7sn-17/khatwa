import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/share/qr_code.dart';
import 'package:khatwa/core/share/share_qr_badge.dart';
import 'package:material_ui/material_ui.dart';

const int _size = 33;
const int _dataCodewords = 36;
const int _eccPerBlock = 16;
const int _blockCount = 4;
const int _dataPerBlock = 9;

List<List<bool>> _reservedMap() {
  final reserved = List<List<bool>>.generate(
    _size,
    (_) => List<bool>.filled(_size, false),
  );
  void mark(int x, int y) {
    if (x >= 0 && y >= 0 && x < _size && y < _size) reserved[y][x] = true;
  }

  for (final origin in <(int, int)>[(0, 0), (_size - 7, 0), (0, _size - 7)]) {
    for (var dy = -1; dy <= 7; dy++) {
      for (var dx = -1; dx <= 7; dx++) {
        mark(origin.$1 + dx, origin.$2 + dy);
      }
    }
  }
  for (var i = 8; i <= _size - 9; i++) {
    mark(i, 6);
    mark(6, i);
  }
  for (var dy = -2; dy <= 2; dy++) {
    for (var dx = -2; dx <= 2; dx++) {
      mark(_size - 7 + dx, _size - 7 + dy);
    }
  }
  for (var i = 0; i <= 5; i++) {
    mark(8, i);
  }
  mark(8, 7);
  mark(8, 8);
  mark(7, 8);
  for (var i = 9; i < 15; i++) {
    mark(14 - i, 8);
  }
  for (var i = 0; i < 8; i++) {
    mark(_size - 1 - i, 8);
  }
  for (var i = 8; i < 15; i++) {
    mark(8, _size - 15 + i);
  }
  mark(8, _size - 8);
  return reserved;
}

List<int> _formatBits(QrCode qr) {
  int get(int x, int y) => qr.isDark(x, y) ? 1 : 0;
  final first = <int>[];
  for (var i = 0; i <= 5; i++) {
    first.add(get(8, i));
  }
  first
    ..add(get(8, 7))
    ..add(get(8, 8))
    ..add(get(7, 8));
  for (var i = 9; i < 15; i++) {
    first.add(get(14 - i, 8));
  }
  final second = <int>[];
  for (var i = 0; i < 8; i++) {
    second.add(get(_size - 1 - i, 8));
  }
  for (var i = 8; i < 15; i++) {
    second.add(get(8, _size - 15 + i));
  }
  expect(second, first, reason: 'both format-information copies must agree');
  var bits = 0;
  for (var i = 0; i < 15; i++) {
    bits |= first[i] << i;
  }
  return <int>[bits];
}

class _DecodedQr {
  _DecodedQr({
    required this.dataBlocks,
    required this.eccBlocks,
    required this.dataModules,
  });

  final List<List<int>> dataBlocks;
  final List<List<int>> eccBlocks;
  final List<(int, int)> dataModules;
}

_DecodedQr _decodeStream(QrCode qr) {
  final reserved = _reservedMap();
  final stream = <int>[];
  final positions = <(int, int)>[];
  var upward = true;
  for (var right = _size - 1; right >= 1; right -= 2) {
    if (right == 6) right--;
    for (var vert = 0; vert < _size; vert++) {
      final y = upward ? _size - 1 - vert : vert;
      for (var j = 0; j < 2; j++) {
        final x = right - j;
        if (reserved[y][x]) continue;
        var bit = qr.isDark(x, y) ? 1 : 0;
        if ((x + y).isEven) bit ^= 1; // mask 0
        stream.add(bit);
        positions.add((x, y));
      }
    }
    upward = !upward;
  }
  expect(stream.length, 100 * 8 + 7);
  for (var i = 800; i < stream.length; i++) {
    expect(stream[i], 0, reason: 'remainder bits are zero before masking');
  }
  final codewords = <int>[];
  for (var i = 0; i < 100; i++) {
    var value = 0;
    for (var j = 0; j < 8; j++) {
      value = (value << 1) | stream[i * 8 + j];
    }
    codewords.add(value);
  }
  final dataBlocks = List<List<int>>.generate(_blockCount, (_) => <int>[]);
  final eccBlocks = List<List<int>>.generate(_blockCount, (_) => <int>[]);
  var index = 0;
  for (var i = 0; i < _dataPerBlock; i++) {
    for (var b = 0; b < _blockCount; b++) {
      dataBlocks[b].add(codewords[index++]);
    }
  }
  for (var i = 0; i < _eccPerBlock; i++) {
    for (var b = 0; b < _blockCount; b++) {
      eccBlocks[b].add(codewords[index++]);
    }
  }
  return _DecodedQr(
    dataBlocks: dataBlocks,
    eccBlocks: eccBlocks,
    dataModules: positions.sublist(0, 100 * 8),
  );
}

List<int> _gfTables() {
  final exp = List<int>.filled(512, 0);
  final log = List<int>.filled(256, 0);
  var x = 1;
  for (var i = 0; i < 255; i++) {
    exp[i] = x;
    x <<= 1;
    if ((x & 0x100) != 0) x ^= 0x11D;
  }
  for (var i = 255; i < 512; i++) {
    exp[i] = exp[i - 255];
  }
  for (var i = 0; i < 255; i++) {
    log[exp[i]] = i;
  }
  return <int>[...exp, ...log];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the shared QR code', () {
    test('uses the exact website URL and a version 4-H matrix', () {
      expect(kKhatwaShareUrl, 'https://7sn-17.github.io');
      expect(AppConstants.websiteUrl, kKhatwaShareUrl);
      final qr = kKhatwaShareQr;
      expect(qr.size, _size);
      expect(qr.modules, hasLength(_size));
      expect(qr.modules.every((row) => row.length == _size), isTrue);
    });

    test('decodes back to https://7sn-17.github.io', () {
      final qr = kKhatwaShareQr;
      final format = _formatBits(qr).single;
      final unmasked = format ^ 0x5412;
      expect((unmasked >> 13) & 3, 2, reason: 'ECC level H');
      expect((unmasked >> 10) & 7, 0, reason: 'mask 0');

      final decoded = _decodeStream(qr);
      final bytes = decoded.dataBlocks.expand((block) => block).toList();
      final bits = <int>[];
      for (final byte in bytes) {
        for (var i = 7; i >= 0; i--) {
          bits.add((byte >> i) & 1);
        }
      }
      int read(int start, int length) {
        var value = 0;
        for (var i = 0; i < length; i++) {
          value = (value << 1) | bits[start + i];
        }
        return value;
      }

      expect(read(0, 4), 4, reason: 'byte mode');
      final length = read(4, 8);
      expect(length, 24);
      final text = String.fromCharCodes(<int>[
        for (var i = 0; i < length; i++) read(12 + i * 8, 8),
      ]);
      expect(text, 'https://7sn-17.github.io');
    });

    test('Reed-Solomon ECC is valid for every block', () {
      final decoded = _decodeStream(kKhatwaShareQr);
      final tables = _gfTables();
      final exp = tables.sublist(0, 512);
      final log = tables.sublist(512);
      int multiply(int a, int b) => a == 0 || b == 0 ? 0 : exp[log[a] + log[b]];
      for (var b = 0; b < _blockCount; b++) {
        expect(decoded.dataBlocks[b], hasLength(_dataPerBlock));
        expect(decoded.eccBlocks[b], hasLength(_eccPerBlock));
        final polynomial = <int>[
          ...decoded.dataBlocks[b],
          ...decoded.eccBlocks[b],
        ];
        for (var root = 0; root < _eccPerBlock; root++) {
          final alpha = exp[root];
          var value = 0;
          for (final coefficient in polynomial) {
            value = multiply(value, alpha) ^ coefficient;
          }
          expect(value, 0, reason: 'block $b root $root');
        }
      }
    });

    test('finders, timing, alignment and dark module follow the spec', () {
      final qr = kKhatwaShareQr;
      for (final origin in <(int, int)>[(0, 0), (26, 0), (0, 26)]) {
        for (var dy = 0; dy < 7; dy++) {
          for (var dx = 0; dx < 7; dx++) {
            final expected =
                dx == 0 ||
                dx == 6 ||
                dy == 0 ||
                dy == 6 ||
                (dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4);
            expect(
              qr.isDark(origin.$1 + dx, origin.$2 + dy),
              expected,
              reason: 'finder at $origin ($dx,$dy)',
            );
          }
        }
      }
      for (var i = 0; i < 8; i++) {
        expect(qr.isDark(i, 7), isFalse);
        expect(qr.isDark(7, i), isFalse);
      }
      for (var i = 8; i <= 24; i++) {
        expect(qr.isDark(i, 6), i.isEven, reason: 'timing row $i');
        expect(qr.isDark(6, i), i.isEven, reason: 'timing column $i');
      }
      for (var dy = -2; dy <= 2; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          final expected =
              dx.abs() == 2 || dy.abs() == 2 || (dx == 0 && dy == 0);
          expect(qr.isDark(26 + dx, 26 + dy), expected);
        }
      }
      expect(qr.isDark(8, 25), isTrue, reason: 'fixed dark module');
    });

    test('quiet zone and centre clearing keep function patterns clear', () {
      const badge = 410.0;
      final geometry = ShareQrGeometry.of(
        const Rect.fromLTWH(0, 0, badge, badge),
      );
      expect(geometry.moduleSize, 10);
      expect(geometry.qrRect, const Rect.fromLTWH(40, 40, 330, 330));
      expect(geometry.clearingRect, const Rect.fromLTWH(140, 140, 130, 130));
      // Four modules of quiet zone on every side.
      expect(geometry.qrRect.left - geometry.badgeRect.left, 40);
      expect(geometry.badgeRect.right - geometry.qrRect.right, 40);
      final reserved = _reservedMap();
      for (var y = 10; y < 23; y++) {
        for (var x = 10; x < 23; x++) {
          expect(
            reserved[y][x],
            isFalse,
            reason: 'centre clearing must not cover a function module',
          );
        }
      }
    });

    test('centre clearing stays inside the H error-correction budget', () {
      final decoded = _decodeStream(kKhatwaShareQr);
      final damaged = List<int>.filled(_blockCount, 0);
      for (var codeword = 0; codeword < 100; codeword++) {
        final block = codeword < 36
            ? codeword % _blockCount
            : (codeword - 36) % _blockCount;
        var hit = false;
        for (var bit = 0; bit < 8; bit++) {
          final (x, y) = decoded.dataModules[codeword * 8 + bit];
          if (x >= 10 && x < 23 && y >= 10 && y < 23) hit = true;
        }
        if (hit) damaged[block]++;
      }
      for (final count in damaged) {
        // 16 ECC codewords per block correct up to 8 unknown codeword errors.
        expect(count, lessThanOrEqualTo(8));
      }
    });

    test('rejects text beyond version 4-H byte capacity', () {
      expect(
        () => encodeQr(List<String>.filled(35, 'a').join()),
        throwsArgumentError,
      );
    });
  });
}
