import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/mushaf_metadata.dart';

/// How many pages of the printed mushaf are on the phone and how many bytes
/// they take. Shown quietly in Settings → القراءة.
class MushafPageStats {
  /// Creates a stats snapshot.
  const MushafPageStats({required this.cachedPages, required this.bytes});

  /// How many of the [kMushafPageCount] pages are already saved.
  final int cachedPages;

  /// The disk the saved pages take.
  final int bytes;

  /// A short human size, e.g. `12.4 MB`.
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

/// Why one page could not be saved.
enum MushafDownloadFailure {
  /// The request never reached a server: no connection, or it dropped.
  offline,

  /// A server answered, but not with the page. Never blamed on the user's
  /// connection, and never shown to them.
  unavailable,
}

/// The outcome of trying to save one page.
class MushafPageDownload {
  /// The page is on the phone.
  const MushafPageDownload.saved(File this.file) : failure = null;

  /// The page could not be saved.
  const MushafPageDownload.failed(MushafDownloadFailure this.failure)
    : file = null;

  /// The saved page, or null.
  final File? file;

  /// Why it failed, or null.
  final MushafDownloadFailure? failure;

  /// Whether the page is now on the phone.
  bool get isSaved => file != null;
}

/// The permanent local store of the mushaf page images.
///
/// One file per page (`1.png` … `604.png`) inside a **versioned** folder in the
/// app's support directory — never the OS cache directory, which Android may
/// clear at any time. A page that has landed here is served from the phone
/// forever: not re-downloaded on the next open, after a restart, or after an
/// APK update. Bumping [folderName] (e.g. `…_v2`) is the only thing that can
/// invalidate the set, and it is only for the day the source images themselves
/// change.
class MushafPageStore {
  /// Creates a store over [directory].
  MushafPageStore(this.directory, {http.Client? client})
    : _client = client ?? http.Client();

  /// The versioned folder under the app's support directory.
  static const String folderName = 'mushaf_hafs_v1';

  /// The published page images: one PNG per page, 1..604.
  ///
  /// `raw.githubusercontent.com` is deliberate: every page has a stable URL of
  /// its own, so no server of ours has to hand out links, and range requests
  /// work — an interrupted download resumes instead of starting over.
  static const String sourceTemplate =
      'https://raw.githubusercontent.com/maknon/Quran/main/'
      'pages-hafs/{page}.png';

  /// The URL of [page] (1..604).
  static String urlFor(int page) =>
      sourceTemplate.replaceFirst('{page}', '$page');

  /// The PNG signature every page starts with.
  static const List<int> pngSignature = <int>[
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
  static const List<int> pngEnd = <int>[
    0x49,
    0x45,
    0x4E,
    0x44,
    0xAE,
    0x42,
    0x60,
    0x82,
  ];

  /// A page smaller than this cannot be a real scan of a mushaf page, so a
  /// shorter file is treated as a truncated download, not as a page.
  static const int minimumBytes = 4096;

  /// Where the pages live.
  final Directory directory;

  final http.Client _client;

  /// The file of [page] — whether or not it exists yet.
  File fileFor(int page) => File('${directory.path}/$page.png');

  /// Pages already checked and found complete.
  ///
  /// A saved page never changes, so the check (three reads and a PNG header
  /// comparison) is done once per process and then remembered: rebuilds of the
  /// reader and the 604-cell grid stay free of file I/O.
  final Set<int> _verified = <int>{};

  /// Whether [page] is saved on the phone and looks complete.
  bool hasPage(int page) {
    if (_verified.contains(page)) return true;
    final file = fileFor(page);
    if (!file.existsSync()) return false;
    final length = file.lengthSync();
    if (length < minimumBytes) return false;
    if (!_isCompletePng(file)) return false;
    _verified.add(page);
    return true;
  }

  /// Throws away [page] (and remembers nothing about it), for a file that is
  /// there but cannot be decoded: the reader calls this from its error builder,
  /// and the page is fetched again from scratch.
  void discard(int page) {
    _verified.remove(page);
    final file = fileFor(page);
    if (file.existsSync()) file.deleteSync();
    final part = File('${file.path}.part');
    if (part.existsSync()) part.deleteSync();
  }

  /// How many pages are saved and how much disk they take.
  MushafPageStats stats() {
    var pages = 0;
    var bytes = 0;
    for (var page = 1; page <= kMushafPageCount; page++) {
      final file = fileFor(page);
      if (!file.existsSync()) continue;
      final length = file.lengthSync();
      if (length < minimumBytes) continue;
      pages++;
      bytes += length;
    }
    return MushafPageStats(cachedPages: pages, bytes: bytes);
  }

  /// Downloads [page] and saves it permanently.
  ///
  /// Resumes a partial `.part` file with an HTTP range request, retries with
  /// backoff, verifies the result before it is put in place, and returns the
  /// saved file. Never throws: a failure here is never the user's problem.
  Future<MushafPageDownload> download(int page, {int maxAttempts = 3}) async {
    final target = fileFor(page);
    if (hasPage(page)) return MushafPageDownload.saved(target);
    if (!directory.existsSync()) directory.createSync(recursive: true);
    final part = File('${target.path}.part');
    var failure = MushafDownloadFailure.offline;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final response = await _openRequest(page, part);
        if (response == null) {
          // The range request could not be satisfied; start this file over.
          // The server answered, so this is never a connection report.
          if (part.existsSync()) part.deleteSync();
          failure = MushafDownloadFailure.unavailable;
          continue;
        }
        final append =
            response.statusCode == HttpStatus.partialContent &&
            part.existsSync() &&
            part.lengthSync() > 0;
        final sink = part.openWrite(
          mode: append ? FileMode.append : FileMode.write,
        );
        // Written by hand (not `stream.pipe`) so a dropped connection still
        // flushes what arrived and closes the file: the next attempt resumes
        // from those bytes instead of starting the page over.
        var chunks = 0;
        try {
          await for (final chunk in response.stream) {
            sink.add(chunk);
            chunks++;
            if (chunks % 64 == 0) await sink.flush();
          }
          await sink.flush();
        } finally {
          await sink.close();
        }
        if (!_isCompletePng(part)) {
          // A whole answer arrived but it is not a page: drop it and refetch
          // rather than leave a corrupt file in the store. The server answered,
          // so this is never reported to the user as a connection problem.
          if (part.existsSync()) part.deleteSync();
          failure = MushafDownloadFailure.unavailable;
          continue;
        }
        await part.rename(target.path);
        return MushafPageDownload.saved(fileFor(page));
      } on MushafServerException {
        failure = MushafDownloadFailure.unavailable;
        await Future<void>.delayed(backoffFor(attempt));
      } on Object {
        // Offline, or dropped mid-stream: keep the partial file (the next
        // attempt resumes from it) and back off.
        failure = MushafDownloadFailure.offline;
        await Future<void>.delayed(backoffFor(attempt));
      }
    }
    return MushafPageDownload.failed(failure);
  }

  /// Sends the GET, asking for the rest of the file when a partial one exists.
  ///
  /// Returns null when the server answered "range not satisfiable", which means
  /// the partial file is already the whole page.
  Future<http.StreamedResponse?> _openRequest(int page, File part) async {
    final existing = part.existsSync() ? part.lengthSync() : 0;
    final request = http.Request('GET', Uri.parse(urlFor(page)));
    if (existing > 0) {
      request.headers[HttpHeaders.rangeHeader] = 'bytes=$existing-';
    }
    final response = await _client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode == HttpStatus.requestedRangeNotSatisfiable) {
      return null;
    }
    if (response.statusCode != HttpStatus.ok &&
        response.statusCode != HttpStatus.partialContent) {
      throw MushafServerException(page, response.statusCode);
    }
    return response;
  }

  /// Backoff for [attempt] (1-based): exponential with a little jitter, so a
  /// fleet of phones that lost the same network does not come back in step.
  static Duration backoffFor(int attempt) {
    final base = 400 * (1 << (attempt.clamp(1, 6) - 1));
    return Duration(milliseconds: base + Random().nextInt(250));
  }

  /// Whether [file] is a complete PNG: right signature, enough bytes, and the
  /// `IEND` terminator at the end.
  static bool _isCompletePng(File file) {
    final length = file.lengthSync();
    if (length < minimumBytes) return false;
    final handle = file.openSync();
    try {
      final head = List<int>.filled(pngSignature.length, 0);
      if (handle.readIntoSync(head) != head.length) return false;
      for (var i = 0; i < head.length; i++) {
        if (head[i] != pngSignature[i]) return false;
      }
      handle.setPositionSync(length - pngEnd.length);
      final tail = List<int>.filled(pngEnd.length, 0);
      if (handle.readIntoSync(tail) != tail.length) return false;
      for (var i = 0; i < tail.length; i++) {
        if (tail[i] != pngEnd[i]) return false;
      }
      return true;
    } on Object {
      return false;
    } finally {
      handle.closeSync();
    }
  }
}

/// A server answered with something other than the page. Kept apart from a
/// connection failure so the app never blames the user's internet for an
/// answer it actually received.
class MushafServerException implements Exception {
  /// Creates the exception for [page] answered with [statusCode].
  const MushafServerException(this.page, this.statusCode);

  /// The page that was requested.
  final int page;

  /// The HTTP status the server answered with.
  final int statusCode;

  @override
  String toString() => 'MushafServerException(page $page, HTTP $statusCode)';
}
