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
///   handled by restarting the file cleanly;
/// * a large, fresh download on a server that proves it honours `Range` is
///   split into a few ranged chunks fetched at once, which is what makes a
///   patch land quickly on a fast link.
class PatchDownloader {
  /// Creates a downloader around an HTTP client.
  ///
  /// [parallelThresholdBytes] is the smallest known total for which the
  /// parallel-chunk fast path may be attempted; [maxParallelChunks] caps how
  /// many chunks it will use.
  PatchDownloader(
    this._client, {
    math.Random? random,
    this.parallelThresholdBytes = 8 * 1024 * 1024,
    this.maxParallelChunks = 3,
  }) : _random = random ?? math.Random();

  /// Attempts of the whole download before giving up.
  static const int defaultMaxAttempts = 6;

  /// First retry delay; doubled each attempt.
  static const Duration defaultInitialBackoff = Duration(seconds: 2);

  /// Ceiling for the retry delay.
  static const Duration defaultMaxBackoff = Duration(seconds: 60);

  /// No data for this long during an attempt means the transfer stalled and
  /// the attempt is retried.
  static const Duration stallTimeout = Duration(seconds: 30);

  /// Smallest size (2 MiB) the parallel path aims to give each chunk.
  static const int _chunkFloorBytes = 2 * 1024 * 1024;

  /// The smallest known total that may use the parallel fast path.
  final int parallelThresholdBytes;

  /// The most chunks the parallel fast path will ever use.
  final int maxParallelChunks;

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
  /// A fresh, large download may take the size-gated parallel-chunk fast path;
  /// in every other case — and whenever that path does not work out — the
  /// single-stream path below handles the transfer unchanged.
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
    final marker = File('${destination.path}.part.parallel');
    _dropInterruptedParallel(marker: marker, part: part);

    final knownTotal = expectedSize;
    if (knownTotal != null && _parallelEligible(part, knownTotal)) {
      try {
        if (await _serverAcceptsRanges(url, isCancelled: isCancelled)) {
          await _parallelAttempt(
            url,
            part: part,
            marker: marker,
            total: knownTotal,
            maxAttempts: maxAttempts,
            initialBackoff: initialBackoff,
            maxBackoff: maxBackoff,
            onProgress: onProgress,
            isCancelled: isCancelled,
          );
          await _commit(
            part: part,
            destination: destination,
            expectedSize: knownTotal,
          );
          return;
        }
      } on _Cancelled {
        return;
      } on Object {
        // The fast path is best-effort: the single-stream path below takes
        // over from a clean state, so the user is never worse off.
      }
    }

    Object? lastError;
    var attempt = 0;

    while (attempt < maxAttempts) {
      attempt++;
      try {
        final already = _lengthOf(part);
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

  /// Whether the parallel fast path may be attempted at all.
  ///
  /// It is only ever used for a fresh download (no usable partial — resuming a
  /// partial in parts is out of scope), with a known total at or above the
  /// threshold and at least two chunks available.
  bool _parallelEligible(File part, int expectedSize) =>
      maxParallelChunks >= 2 &&
      expectedSize >= parallelThresholdBytes &&
      expectedSize > 0 &&
      _lengthOf(part) == 0;

  /// Probes [url] with a one-byte ranged request.
  ///
  /// Returns true only when the server proves it honours `Range`: a `206` whose
  /// `Content-Range` matches the requested range, or an `Accept-Ranges: bytes`
  /// header. Anything else (a `200` that ignored the range, an error, a dead
  /// connection) means the single-stream path should be used.
  Future<bool> _serverAcceptsRanges(
    Uri url, {
    bool Function()? isCancelled,
  }) async {
    if (isCancelled != null && isCancelled()) throw const _Cancelled();
    final request = http.Request('GET', url)
      ..headers['Accept-Encoding'] = 'identity'
      ..headers['Range'] = 'bytes=0-0';
    final response = await _client.send(request);
    // Only the status and headers matter; stop the body at once so a server
    // that ignored `Range` does not send the whole file twice.
    await response.stream.listen(null).cancel();
    final acceptRanges = response.headers['accept-ranges']?.toLowerCase();
    final contentRange = response.headers['content-range']?.toLowerCase();
    final matched =
        response.statusCode == 206 &&
        contentRange != null &&
        contentRange.startsWith('bytes 0-0/');
    return matched || acceptRanges == 'bytes';
  }

  /// Downloads [total] bytes as a few ranged chunks written into [part].
  ///
  /// A `<part>.parallel` marker exists for the whole attempt; if it is ever
  /// found on a later run the partial is untrusted (it has holes) and dropped.
  /// On any failure the marker and the partial are removed and the error is
  /// rethrown so the caller can fall back to the single-stream path.
  Future<void> _parallelAttempt(
    Uri url, {
    required File part,
    required File marker,
    required int total,
    required int maxAttempts,
    required Duration initialBackoff,
    required Duration maxBackoff,
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final ranges = _chunkRanges(total);
    await marker.writeAsString('in-progress', flush: true);
    final progress = _ParallelProgress(
      total: total,
      chunkCount: ranges.length,
      onProgress: onProgress,
    );
    RandomAccessFile? file;
    try {
      final opened = await part.open(mode: FileMode.write);
      file = opened;
      await Future.wait<void>([
        for (var i = 0; i < ranges.length; i++)
          _downloadChunk(
            url,
            file: opened,
            index: i,
            start: ranges[i].start,
            end: ranges[i].end,
            maxAttempts: maxAttempts,
            initialBackoff: initialBackoff,
            maxBackoff: maxBackoff,
            progress: progress,
            isCancelled: isCancelled,
          ),
      ]);
      if (progress.cancelled) throw const _Cancelled();
      final failure = progress.error;
      if (failure != null) {
        throw PatchException('parallel chunk failed: $failure');
      }
      final length = part.lengthSync();
      if (length != total) {
        throw PatchException(
          'parallel size mismatch: got $length, expected $total',
        );
      }
      _deleteIfExists(marker);
    } on Object {
      _deleteIfExists(marker);
      _deleteIfExists(part);
      rethrow;
    } finally {
      await file?.close();
    }
  }

  /// Splits [total] into `2..maxParallelChunks` contiguous ranges.
  ///
  /// The width is `clamp(total ~/ 2 MiB, 2, maxParallelChunks)`, so each chunk
  /// is at least ~2 MiB for anything above the threshold.
  List<({int start, int end})> _chunkRanges(int total) {
    final count = math.min(
      math.max(total ~/ _chunkFloorBytes, 2),
      maxParallelChunks,
    );
    final size = (total + count - 1) ~/ count;
    return [
      for (var start = 0; start < total; start += size)
        (start: start, end: math.min(start + size, total) - 1),
    ];
  }

  /// Fetches one chunk, retrying like the single-stream path.
  ///
  /// Never throws once its retries are spent: it records the cause in
  /// [progress] so the whole attempt can be abandoned by the caller.
  Future<void> _downloadChunk(
    Uri url, {
    required RandomAccessFile file,
    required int index,
    required int start,
    required int end,
    required int maxAttempts,
    required Duration initialBackoff,
    required Duration maxBackoff,
    required _ParallelProgress progress,
    bool Function()? isCancelled,
  }) async {
    var attempt = 0;
    while (attempt < maxAttempts) {
      if (progress.stopped) return;
      if (isCancelled != null && isCancelled()) {
        progress.markCancelled();
        return;
      }
      attempt++;
      try {
        await _streamChunk(
          url,
          file: file,
          index: index,
          start: start,
          end: end,
          progress: progress,
          isCancelled: isCancelled,
        );
        return;
      } on _Cancelled {
        progress.markCancelled();
        return;
      } on Object catch (error) {
        if (isCancelled != null && isCancelled()) {
          progress.markCancelled();
          return;
        }
        if (attempt >= maxAttempts) {
          progress.markFailed(error);
          return;
        }
        await Future.any<void>([
          Future<void>.delayed(
            backoffFor(
              attempt,
              initial: initialBackoff,
              max: maxBackoff,
              random: _random,
            ),
          ),
          progress.whenStopped,
        ]);
      }
    }
  }

  /// Streams one ranged chunk straight into [file] at its offset.
  ///
  /// The `setPositionSync` + `writeFromSync` pair shares the event-loop turn,
  /// so concurrent chunks can never interleave their writes.
  Future<void> _streamChunk(
    Uri url, {
    required RandomAccessFile file,
    required int index,
    required int start,
    required int end,
    required _ParallelProgress progress,
    bool Function()? isCancelled,
  }) async {
    final expected = end - start + 1;
    final request = http.Request('GET', url)
      ..headers['Accept-Encoding'] = 'identity'
      ..headers['Range'] = 'bytes=$start-$end';
    final response = await _client.send(request);
    if (response.statusCode != 206) {
      throw PatchException('HTTP ${response.statusCode} for chunk $index');
    }
    var offset = start;
    await for (final chunk in response.stream.timeout(stallTimeout)) {
      if (isCancelled != null && isCancelled()) throw const _Cancelled();
      if (progress.stopped) return;
      file
        ..setPositionSync(offset)
        ..writeFromSync(chunk);
      offset += chunk.length;
      progress.update(index, offset - start);
    }
    if (offset - start != expected) {
      throw PatchException(
        'chunk $index short: got ${offset - start}, expected $expected',
      );
    }
  }

  /// Removes a partial left by an interrupted parallel attempt.
  ///
  /// A parallel partial can have holes, so it must never be treated as a
  /// resumable `.part`; the marker is what tells the two apart.
  void _dropInterruptedParallel({required File marker, required File part}) {
    if (!marker.existsSync()) return;
    _deleteIfExists(marker);
    _deleteIfExists(part);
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
    final length = part.lengthSync();
    if (expectedSize != null && length != expectedSize) {
      throw PatchException(
        'patch size mismatch: got $length, expected $expectedSize',
      );
    }
    if (destination.existsSync()) destination.deleteSync();
    await part.rename(destination.path);
  }

  int _lengthOf(File file) => file.existsSync() ? file.lengthSync() : 0;

  void _deleteIfExists(File file) {
    if (file.existsSync()) file.deleteSync();
  }
}

/// Aggregates per-chunk progress and carries the abort signal between chunks.
class _ParallelProgress {
  _ParallelProgress({
    required this.total,
    required int chunkCount,
    this.onProgress,
  }) : _written = List<int>.filled(chunkCount, 0);

  /// The known total size, reported alongside the aggregate.
  final int total;

  /// The caller's progress callback, invoked only on forward movement.
  final void Function(int received, int? total)? onProgress;

  final List<int> _written;
  final Completer<void> _stopSignal = Completer<void>();
  int _highWater = 0;
  bool _stopped = false;

  /// Whether the caller cancelled the download.
  bool cancelled = false;

  /// The first chunk failure, if any.
  Object? error;

  /// Whether the whole attempt has been aborted.
  bool get stopped => _stopped;

  /// Completes as soon as the attempt is aborted, to cut retry delays short.
  Future<void> get whenStopped => _stopSignal.future;

  /// Records [written] bytes for chunk [index] and reports the new total,
  /// never going backwards.
  void update(int index, int written) {
    _written[index] = written;
    var sum = 0;
    for (final value in _written) {
      sum += value;
    }
    if (sum <= _highWater) return;
    _highWater = sum;
    onProgress?.call(sum, total);
  }

  /// Records a chunk failure and aborts the attempt.
  void markFailed(Object cause) {
    error ??= cause;
    _stop();
  }

  /// Records a caller cancellation and aborts the attempt.
  void markCancelled() {
    cancelled = true;
    _stop();
  }

  void _stop() {
    _stopped = true;
    if (!_stopSignal.isCompleted) _stopSignal.complete();
  }
}
