import 'dart:typed_data';

/// The PNG signature every real image starts with.
const List<int> kPngSignature = <int>[
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
];

/// The `IEND` chunk (with its CRC) every complete PNG ends with.
///
/// A truncated encode never reaches it, which makes the tail a cheap proof that
/// the file is whole — the check both the certificate export and the shared
/// mushaf page rely on before a file leaves the phone.
const List<int> kPngEnd = <int>[0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82];

/// Whether [bytes] is a whole PNG: the signature at the front, `IEND` at the
/// end, and enough bytes to hold both.
bool isCompletePng(List<int> bytes) {
  if (bytes.length < kPngSignature.length + kPngEnd.length) return false;
  for (var i = 0; i < kPngSignature.length; i++) {
    if (bytes[i] != kPngSignature[i]) return false;
  }
  final tail = bytes.length - kPngEnd.length;
  for (var i = 0; i < kPngEnd.length; i++) {
    if (bytes[tail + i] != kPngEnd[i]) return false;
  }
  return true;
}
