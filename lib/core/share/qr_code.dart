/// Pure-Dart QR encoder for Khatwa's fixed share URL.
///
/// No plugin, no native code and no new asset: the matrix is computed from the
/// fixed URL with QR Code Model 2, version 4, ECC level H (33×33, four blocks,
/// 36 data codewords + 64 Reed–Solomon codewords), byte mode, mask 0. The high
/// error-correction level keeps the code reliable with the centred app icon and
/// app name that the shared QR badge draws over its middle.
library;

/// The exact URL every shared Khatwa image opens.
const String kKhatwaShareUrl = 'https://7sn-17.github.io';

/// A square QR matrix; `modules[y][x]` true means a dark module.
class QrCode {
  /// Creates a matrix.
  const QrCode(this.size, this.modules);

  /// Side length in modules (33 for version 4).
  final int size;

  /// Row-major modules; dark = true.
  final List<List<bool>> modules;

  /// Whether the module at ([x], [y]) is dark (out of bounds = light).
  bool isDark(int x, int y) =>
      x >= 0 && y >= 0 && x < size && y < size && modules[y][x];
}

/// The fixed share QR for [kKhatwaShareUrl].
final QrCode kKhatwaShareQr = encodeQr(kKhatwaShareUrl);

/// Encodes [text] as a QR Code Model 2, version 4-H, byte mode, mask 0.
///
/// Only short URLs (up to 34 bytes) are needed here; a longer string throws
/// rather than silently producing an unscannable code.
QrCode encodeQr(String text) {
  final bytes = text.codeUnits;
  if (bytes.length > 34) {
    throw ArgumentError.value(text, 'text', 'fits version 4-H byte mode');
  }
  const version = 4;
  const size = version * 4 + 17; // 33
  const dataCodewords = 36;
  const blockCount = 4;
  const dataPerBlock = 9;
  const eccPerBlock = 16;

  // --- Data codewords: byte mode, 8-bit length, bytes, terminator, pads. ---
  final bits = <int>[];
  void appendBits(int value, int length) {
    for (var i = length - 1; i >= 0; i--) {
      bits.add((value >> i) & 1);
    }
  }

  appendBits(0x4, 4); // byte mode
  appendBits(bytes.length, 8);
  for (final b in bytes) {
    appendBits(b, 8);
  }
  for (var i = 0; i < 4 && bits.length < dataCodewords * 8; i++) {
    bits.add(0);
  }
  while (bits.length % 8 != 0) {
    bits.add(0);
  }
  final data = <int>[];
  for (var i = 0; i < bits.length; i += 8) {
    var value = 0;
    for (var j = 0; j < 8; j++) {
      value = (value << 1) | bits[i + j];
    }
    data.add(value);
  }
  var pad = 0;
  while (data.length < dataCodewords) {
    data.add(pad.isEven ? 0xEC : 0x11);
    pad++;
  }

  // Version 4-H has four blocks of 9 data + 16 ECC codewords; blocks are
  // interleaved data-first, then ECC, per the QR specification.
  final dataBlocks = <List<int>>[];
  final eccBlocks = <List<int>>[];
  for (var b = 0; b < blockCount; b++) {
    final block = data.sublist(b * dataPerBlock, (b + 1) * dataPerBlock);
    dataBlocks.add(block);
    eccBlocks.add(_reedSolomon(block, eccPerBlock));
  }
  final codewords = <int>[];
  for (var i = 0; i < dataPerBlock; i++) {
    for (final block in dataBlocks) {
      codewords.add(block[i]);
    }
  }
  for (var i = 0; i < eccPerBlock; i++) {
    for (final block in eccBlocks) {
      codewords.add(block[i]);
    }
  }

  final stream = <int>[];
  void appendByte(int value) {
    for (var i = 7; i >= 0; i--) {
      stream.add((value >> i) & 1);
    }
  }

  codewords.forEach(appendByte);

  // --- Function patterns and reserved map. ---
  final modules = List<List<bool>>.generate(
    size,
    (_) => List<bool>.filled(size, false),
  );
  final reserved = List<List<bool>>.generate(
    size,
    (_) => List<bool>.filled(size, false),
  );
  void setFunction(int x, int y, bool dark) {
    if (x < 0 || y < 0 || x >= size || y >= size) return;
    modules[y][x] = dark;
    reserved[y][x] = true;
  }

  void drawFinder(int ox, int oy) {
    for (var dy = -1; dy <= 7; dy++) {
      for (var dx = -1; dx <= 7; dx++) {
        final x = ox + dx;
        final y = oy + dy;
        if (dx < 0 || dx > 6 || dy < 0 || dy > 6) {
          setFunction(x, y, false); // separator
        } else {
          final dark =
              dx == 0 ||
              dx == 6 ||
              dy == 0 ||
              dy == 6 ||
              (dx >= 2 && dx <= 4 && dy >= 2 && dy <= 4);
          setFunction(x, y, dark);
        }
      }
    }
  }

  drawFinder(0, 0);
  drawFinder(size - 7, 0);
  drawFinder(0, size - 7);

  // Timing patterns (between the separators).
  for (var i = 8; i <= size - 9; i++) {
    setFunction(i, 6, i.isEven);
    setFunction(6, i, i.isEven);
  }

  // Version 4 has one alignment pattern centred at (26, 26).
  const align = size - 7; // 26
  for (var dy = -2; dy <= 2; dy++) {
    for (var dx = -2; dx <= 2; dx++) {
      final dark = dx.abs() == 2 || dy.abs() == 2 || (dx == 0 && dy == 0);
      setFunction(align + dx, align + dy, dark);
    }
  }

  // Format information: ECC H = 10 (2), mask 0.
  const eccFormatBits = 2; // H
  const mask = 0;
  const formatData = (eccFormatBits << 3) | mask;
  var formatRem = formatData;
  for (var i = 0; i < 10; i++) {
    formatRem = (formatRem << 1) ^ ((formatRem >> 9) * 0x537);
  }
  final formatBits = ((formatData << 10) | formatRem) ^ 0x5412;
  bool formatBit(int i) => ((formatBits >> i) & 1) == 1;

  for (var i = 0; i <= 5; i++) {
    setFunction(8, i, formatBit(i));
  }
  setFunction(8, 7, formatBit(6));
  setFunction(8, 8, formatBit(7));
  setFunction(7, 8, formatBit(8));
  for (var i = 9; i < 15; i++) {
    setFunction(14 - i, 8, formatBit(i));
  }
  for (var i = 0; i < 8; i++) {
    setFunction(size - 1 - i, 8, formatBit(i));
  }
  for (var i = 8; i < 15; i++) {
    setFunction(8, size - 15 + i, formatBit(i));
  }
  setFunction(8, size - 8, true); // fixed dark module

  // --- Place the data + ECC bits in the zigzag, applying mask 0. ---
  var bitIndex = 0;
  var upward = true;
  for (var right = size - 1; right >= 1; right -= 2) {
    if (right == 6) right--;
    for (var vert = 0; vert < size; vert++) {
      final y = upward ? size - 1 - vert : vert;
      for (var j = 0; j < 2; j++) {
        final x = right - j;
        if (reserved[y][x]) continue;
        var bit = bitIndex < stream.length ? stream[bitIndex] : 0;
        if ((x + y).isEven) bit ^= 1; // mask 0
        modules[y][x] = bit == 1;
        bitIndex++;
      }
    }
    upward = !upward;
  }
  assert(
    bitIndex == stream.length + 7,
    'every data and remainder bit is placed in the zigzag',
  );

  return QrCode(size, modules);
}

const int _gfPrimitive = 0x11D;
final List<int> _gfExp = _buildExp();
final List<int> _gfLog = _buildLog();

List<int> _buildExp() {
  final exp = List<int>.filled(512, 0);
  var x = 1;
  for (var i = 0; i < 255; i++) {
    exp[i] = x;
    x <<= 1;
    if ((x & 0x100) != 0) x ^= _gfPrimitive;
  }
  for (var i = 255; i < 512; i++) {
    exp[i] = exp[i - 255];
  }
  return exp;
}

List<int> _buildLog() {
  final log = List<int>.filled(256, 0);
  for (var i = 0; i < 255; i++) {
    log[_gfExp[i]] = i;
  }
  return log;
}

int _gfMul(int a, int b) =>
    a == 0 || b == 0 ? 0 : _gfExp[_gfLog[a] + _gfLog[b]];

List<int> _reedSolomon(List<int> data, int degree) {
  // Generator polynomial ∏(x - α^i), i = 0..degree-1, descending coefficients.
  var generator = <int>[1];
  for (var i = 0; i < degree; i++) {
    final next = List<int>.filled(generator.length + 1, 0);
    for (var j = 0; j < generator.length; j++) {
      next[j] ^= generator[j];
      next[j + 1] ^= _gfMul(generator[j], _gfExp[i]);
    }
    generator = next;
  }
  final rem = List<int>.filled(degree, 0);
  for (final b in data) {
    final factor = b ^ rem[0];
    for (var i = 0; i < degree - 1; i++) {
      rem[i] = rem[i + 1];
    }
    rem[degree - 1] = 0;
    for (var i = 0; i < degree; i++) {
      rem[i] ^= _gfMul(generator[i + 1], factor);
    }
  }
  return rem;
}
