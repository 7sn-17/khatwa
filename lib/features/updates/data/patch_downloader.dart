import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/domain/patch_manifest.dart';

/// Thrown internally when the caller cancels; never surfaces.
class _Cancelled implements Exception {
  const _Cancelled();
}

/// A resumable, retrying downloader for OTA patch files.
///
/// Robustness is the whole point:
///
/// * the bytes land in `<path>.part` and are only moved onto `<path>` in one
///   step after a size check, so an app kill, a reboot or a power loss leaves
///   either the previous state or a resumable partial — never a half file that
///   looks complete;
/// * a partial survives the app dying, and the next run continues it with an
///   HTTP `Range` request instead of starting over;
/// * transient failures (dropped connection, timeout, `5xx`, disk hiccup) retry
///   with exponential backoff plus jitter, so a weak or flapping connection
///   eventually gets the file without hammering the server;
/// * a server that ignores `Range` (answers `200` to a ranged request) is
///   handled by restarting the file cleanly.
class PatchDownloader {
  /// Creates a downloader around [client].
  PatchDownloader(this._client, {math.Random? random})
    : _random = random ?? math.Random();

  /// Attempts of the whole download before giving up.
  static const int defaultMaxAttempts = 6;

  /// First retry delay; doubled each attempt.
  static const Duration defaultInitialBackoff = Duration(seconds: 2);

  /// Ceiling for the retry delay.
  static const Duration defaultMaxBackoff = Duration(seconds: 60);

  /// No data for this long during an attempt means the transfer stalled and
  /// the attempt is retried.
  static const Duration stallTimeout = Duration(seconds: 30);

  final http.Client _client;
  final math.Random _random;

  /// The `Range` header for a partial download, or null to request everything.
  static String? rangeHeader(int bytesAlreadyDownloaded) =>
      bytesAlreadyDownloaded > 0 ? 'bytes=$bytesAlreadyDownloaded-' : null;

  /// The delay before retry number [attempt] (1-based): exponential, capped,
  /// with ±25% jitter so many devices never retry in lockstep. The result never
  /// exceeds [max].
  static Duration backoffFor(
    int attempt, {
    Duration initial = defaultInitialBackoff,
    Duration max = defaultMaxBackoff,
    math.Random? random,
  }) {
    final exponent = math.min(attempt - 1, 20);
    final base = initial.inMilliseconds * (1 << exponent);
    final capped = math.min(base, max.inMilliseconds);
    final jitter = 0.75 + (random ?? math.Random()).nextDouble() * 0.5;
    final jittered = (capped * jitter).round();
    return Duration(milliseconds: math.min(jittered, max.inMilliseconds));
  }

  /// Downloads [url] into [destination], resuming any partial file.
  ///
  /// Throws [PatchException] when every attempt failed.
  Future<void> download(
    Uri url, {
    required File destination,
    int? expectedSize,
    int maxAttempts = defaultMaxAttempts,
    Duration initialBackoff = defaultInitialBackoff,
    Duration maxBackoff = defaultMaxBackoff,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final part = File('${destination.path}.part');
    Object? lastError;
    var attempt = 0;

    while (attempt < maxAttempts) {
      attempt++;
      try {
        final already = await _lengthOf(part);
        await _attempt(
          url,
          part: part,
          already: already,
          onProgress: onProgress,
          isCancelled: isCancelled,
        );
        await _commit(
          part: part,
          destination: destination,
          expectedSize: expectedSize,
        );
        return;
      } on _Cancelled {
        return;
      } on Object catch (error) {
        lastError = error;
        if (isCancelled != null && isCancelled()) return;
        if (attempt >= maxAttempts) break;
        await Future<void>.delayed(
          backoffFor(
            attempt,
            initial: initialBackoff,
            max: maxBackoff,
            random: _random,
          ),
        );
      }
    }
    throw PatchException(
      'download failed after $attempt attempt(s): $lastError',
    );
  }

  Future<void> _attempt(
    Uri url, {
    required File part,
    required int already,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final request = http.Request('GET', url)
      // No gzip, so byte offsets for a resume line up exactly.
      ..headers['Accept-Encoding'] = 'identity';
    final range = rangeHeader(already);
    if (range != null) request.headers['Range'] = range;

    final response = await _client.send(request);
    if (response.statusCode == 416) {
      // Our partial is not usable; drop it and let the retry start fresh.
      await part.writeAsBytes(const <int>[]);
      throw const PatchException('range not satisfiable; restarting');
    }

    late final FileMode mode;
    var received = already;
    if (response.statusCode == 206) {
      mode = already > 0 ? FileMode.append : FileMode.write;
    } else if (response.statusCode == 200) {
      // Whole file (a fresh start, or the server ignored `Range`).
      mode = FileMode.write;
      received = 0;
    } else {
      throw PatchException('HTTP ${response.statusCode} for the patch file');
    }

    final remaining = response.contentLength;
    final total = remaining == null ? null : received + remaining;

    final sink = part.openWrite(mode: mode);
    try {
      await for (final chunk in response.stream.timeout(stallTimeout)) {
        if (isCancelled != null && isCancelled()) throw const _Cancelled();
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// Verifies the finished part and moves it onto [destination] in one step.
  Future<void> _commit({
    required File part,
    required File destination,
    int? expectedSize,
  }) async {
    final length = await part.length();
    if (expectedSize != null && length != expectedSize) {
      throw PatchException(
        'patch size mismatch: got $length, expected $expectedSize',
      );
    }
    if (await destination.exists()) await destination.delete();
    await part.rename(destination.path);
  }

  Future<int> _lengthOf(File file) async =>
      await file.exists() ? file.length() : 0;
}
