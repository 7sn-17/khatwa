import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:brotli_fast/brotli_fast.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';

/// Why one font chunk could not be installed.
enum QcfChunkFailure {
  /// The request never reached a server: no connection, or it dropped.
  offline,

  /// A server answered, but not with the font.
  unavailable,

  /// The bytes arrived but did not match the manifest, or could not be stored.
  corrupt,
}

/// The outcome of trying to install one page font.
class QcfChunkResult {
  const QcfChunkResult.saved() : failure = null;
  const QcfChunkResult.failed(QcfChunkFailure this.failure);

  /// Why it failed, or null.
  final QcfChunkFailure? failure;

  /// Whether the chunk is now on the phone.
  bool get isSaved => failure == null;
}

/// How much of the mushaf is on the phone.
class QcfPackStats {
  /// Creates a stats snapshot.
  const QcfPackStats({
    required this.installed,
    required this.total,
    required this.bytes,
  });

  /// How many page fonts are stored.
  final int installed;

  /// How many there are in all ([kQcfPageCount]).
  final int total;

  /// The disk the stored (compressed) fonts take.
  final int bytes;

  /// Completion, 0–100, for «تحميل القرآن».
  int get percent => total == 0 ? 0 : (installed * 100) ~/ total;

  /// Whether every page font is on the phone.
  bool get isComplete => installed >= total;

  /// A short human size, e.g. `93.4 MB`.
  String get readableSize {
    if (bytes < 1024) return '$bytes B';
    const units = <String>['KB', 'MB', 'GB'];
    var value = bytes / 1024;
    var unit = 0;
    while (value >= 1024 && unit < units.length - 1) {
      value /= 1024;
      unit++;
    }
    return '${value.toStringAsFixed(value < 10 ? 1 : 0)} ${units[unit]}';
  }
}

/// What the download sweep needs from the store, so the sweep can be tested
/// without touching the disk or the network.
abstract interface class QcfChunkSource {
  /// Whether [page]'s font is on the phone.
  bool hasPage(int page);

  /// Installs [page]'s font, or says why it could not.
  Future<QcfChunkResult> install(int page);

  /// How much of the mushaf is stored.
  QcfPackStats stats();
}

/// The permanent local store of the 604 page fonts.
///
/// One **Brotli-compressed** file per page (`1.br` … `604.br`) in a versioned
/// folder of the app's support directory — never the OS cache, which Android
/// may clear. A page that has landed stays for the life of the install: not
/// re-fetched on the next open, after a restart or after an APK update. Bumping
/// [folderName] is the only thing that can invalidate the set.
///
/// A chunk is **downloaded whole** rather than resumed: at ~344 KB a restart of
/// one chunk is trivial, while a `.part` continued against a different encoding
/// or mirror would produce a file whose corruption is only found after a full
/// download. Resume lives one level up, in the queue, which is derived from the
/// disk. The bytes are verified against the manifest's SHA-256 **after
/// inflation**, then compressed and renamed into place atomically.
class QcfPackStore implements QcfChunkSource {
  /// Creates a store over [directory].
  QcfPackStore(this.directory, {required this.expected, http.Client? client})
    : _client = client ?? http.Client();

  /// The versioned folder under the app's support directory.
  static const String folderName = 'mushaf_qcf_v2';

  /// A real page font is never this small, so a shorter file is a bad answer.
  static const int minimumBytes = 32 * 1024;

  /// Cap on one chunk request.
  static const Duration requestTimeout = Duration(seconds: 45);

  /// Where the fonts live.
  final Directory directory;

  final Map<int, QcfFontEntry> expected;
  final http.Client _client;

  /// Pages already checked and found stored, so a rebuild does no file I/O.
  final Set<int> _present = <int>{};

  /// The stored (compressed) file of [page], whether or not it exists.
  File fileFor(int page) => File('${directory.path}/$page.br');

  /// Whether [page]'s font is on the phone.
  @override
  bool hasPage(int page) {
    if (_present.contains(page)) return true;
    final file = fileFor(page);
    if (!file.existsSync() || file.lengthSync() <= 0) return false;
    _present.add(page);
    return true;
  }

  /// How many fonts are stored and how much disk they take.
  @override
  QcfPackStats stats() {
    var installed = 0;
    var bytes = 0;
    for (var page = 1; page <= kQcfPageCount; page++) {
      final file = fileFor(page);
      if (!file.existsSync()) continue;
      final length = file.lengthSync();
      if (length <= 0) continue;
      installed++;
      bytes += length;
    }
    return QcfPackStats(
      installed: installed,
      total: kQcfPageCount,
      bytes: bytes,
    );
  }

  /// The raw TTF of [page], inflated in memory, or null when it is not stored.
  ///
  /// A file that will not inflate is discarded (and the page becomes pending
  /// again) instead of throwing at the paint site.
  Future<Uint8List?> fontBytes(int page) async {
    if (!hasPage(page)) return null;
    try {
      final packed = await fileFor(page).readAsBytes();
      // Inflating ~0.33 MB of TTF is milliseconds of pure CPU. On the UI
      // isolate it landed inside whatever frame asked for the font — for a
      // neighbour page, that was the middle of the member's swipe, which is
      // exactly the first-turn stutter. Decode beside the frame pipeline,
      // the way [_store] already encodes.
      return await Isolate.run(() => brotliDecode(packed));
    } on Object {
      discard(page);
      return null;
    }
  }

  /// Throws [page] away so it is fetched again from scratch.
  void discard(int page) {
    _present.remove(page);
    final file = fileFor(page);
    if (file.existsSync()) file.deleteSync();
    final part = File('${file.path}.part');
    if (part.existsSync()) part.deleteSync();
  }

  /// Downloads [page]'s font and installs it, or says why it could not.
  ///
  /// Tries the mirrors in order, verifies the manifest's SHA-256, compresses,
  /// and renames into place. Never throws.
  @override
  Future<QcfChunkResult> install(int page) async {
    if (hasPage(page)) return const QcfChunkResult.saved();
    final entry = expected[page];
    if (entry == null || entry.sha256.isEmpty) {
      return const QcfChunkResult.failed(QcfChunkFailure.corrupt);
    }
    var failure = QcfChunkFailure.unavailable;

    for (final uri in QcfFontSource.mirrorsFor(page)) {
      try {
        final response = await _client.get(uri).timeout(requestTimeout);
        if (response.statusCode != HttpStatus.ok) {
          failure = QcfChunkFailure.unavailable;
          continue;
        }
        final bytes = response.bodyBytes;
        if (bytes.length < minimumBytes ||
            bytes.length != entry.bytes ||
            _sha256(bytes) != entry.sha256) {
          // A whole answer arrived but it is not the font: the server answered,
          // so this is never reported as the member's connection.
          failure = QcfChunkFailure.corrupt;
          continue;
        }
        await _store(page, bytes);
        return const QcfChunkResult.saved();
      } on TimeoutException {
        failure = QcfChunkFailure.offline;
      } on SocketException {
        failure = QcfChunkFailure.offline;
      } on http.ClientException {
        failure = QcfChunkFailure.offline;
      } on FileSystemException {
        // Disk full or permission: fail soft, and let the sweep try later.
        return const QcfChunkResult.failed(QcfChunkFailure.corrupt);
      } on Object {
        failure = QcfChunkFailure.offline;
      }
    }
    return QcfChunkResult.failed(failure);
  }

  Future<void> _store(int page, Uint8List bytes) async {
    // Compressing ~350 KB at quality 11 takes a few hundred ms: keep it off the
    // frame pipeline.
    final packed = await Isolate.run(() => brotliEncode(bytes, quality: 11));
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final target = fileFor(page);
    final part = File('${target.path}.part');
    await part.writeAsBytes(packed, flush: true);
    await part.rename(target.path);
    _present.add(page);
  }

  static String _sha256(List<int> bytes) => sha256.convert(bytes).toString();

  /// Backoff for [attempt] (1-based): exponential with jitter, so a fleet that
  /// lost the same network does not come back in step.
  static Duration backoffFor(int attempt) {
    final base = 400 * (1 << (attempt.clamp(1, 6) - 1));
    return Duration(milliseconds: base + Random().nextInt(250));
  }
}
