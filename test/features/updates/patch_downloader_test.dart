import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/updates/data/patch_downloader.dart';
import 'package:khatwa/features/updates/domain/patch_manifest.dart';

void main() {
  final body = List<int>.generate(1000, (i) => i % 256);
  final url = Uri.parse('https://example.com/18-arm64-v8a.fptc');

  Future<Directory> tempDir() async {
    final dir = await Directory.systemTemp.createTemp('khatwa_dl_test');
    addTearDown(() async {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    return dir;
  }

  test('downloads a file in one attempt and writes it atomically', () async {
    final dir = await tempDir();
    final destination = File('${dir.path}/patch.fptc');
    final client = MockClient(
      (request) async => http.Response.bytes(body, 200),
    );

    await PatchDownloader(client)
        .download(url, destination: destination, expectedSize: body.length);

    expect(await destination.readAsBytes(), body);
    expect(File('${destination.path}.part').existsSync(), isFalse);
  });

  test('resumes a partial download with a Range request', () async {
    final dir = await tempDir();
    final destination = File('${dir.path}/patch.fptc');
    // Left over from a run that was killed: the first 400 bytes.
    await File('${destination.path}.part').writeAsBytes(body.sublist(0, 400));

    String? sawRange;
    final client = MockClient((request) async {
      sawRange = request.headers['Range'];
      return http.Response.bytes(body.sublist(400), 206);
    });

    await PatchDownloader(client)
        .download(url, destination: destination, expectedSize: body.length);

    expect(sawRange, 'bytes=400-');
    expect(await destination.readAsBytes(), body);
  });

  test(
    'restarts cleanly when the server ignores Range and answers 200',
    () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      await File('${destination.path}.part').writeAsBytes(body.sublist(0, 400));

      final client = MockClient(
        (request) async => http.Response.bytes(body, 200),
      );

      await PatchDownloader(client)
          .download(url, destination: destination, expectedSize: body.length);

      // No duplicated prefix: the whole file, once.
      expect(await destination.readAsBytes(), body);
    },
  );

  test('retries a transient 500 and then succeeds', () async {
    final dir = await tempDir();
    final destination = File('${dir.path}/patch.fptc');
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      if (calls == 1) return http.Response('boom', 500);
      return http.Response.bytes(body, 200);
    });

    await PatchDownloader(client).download(
      url,
      destination: destination,
      expectedSize: body.length,
      initialBackoff: const Duration(milliseconds: 1),
      maxBackoff: const Duration(milliseconds: 2),
    );

    expect(calls, 2);
    expect(await destination.readAsBytes(), body);
  });

  test('fails when the size does not match and gives up at once', () async {
    final dir = await tempDir();
    final destination = File('${dir.path}/patch.fptc');
    final client = MockClient(
      (request) async => http.Response.bytes(body, 200),
    );

    await expectLater(
      PatchDownloader(client).download(
        url,
        destination: destination,
        expectedSize: body.length + 1,
        maxAttempts: 1,
      ),
      throwsA(isA<PatchException>()),
    );
    // The partial stays for a later, resumable retry.
    expect(File('${destination.path}.part').existsSync(), isTrue);
  });

  group('parallel fast path', () {
    // A server that slices `data` exactly as the Range header asks.
    MockClient rangeCapable(List<int> data, {required List<String> ranged}) {
      return MockClient((request) async {
        final range = request.headers['Range'];
        if (range == null) return http.Response.bytes(data, 200);
        ranged.add(range);
        final match = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
        final start = int.parse(match.group(1)!);
        final end = int.parse(match.group(2)!);
        return http.Response.bytes(
          data.sublist(start, end + 1),
          206,
          headers: {'content-range': 'bytes $start-$end/${data.length}'},
        );
      });
    }

    test('is not used below the threshold', () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      final ranged = <String>[];
      final client = rangeCapable(body, ranged: ranged);

      await PatchDownloader(client)
          .download(url, destination: destination, expectedSize: body.length);

      // One plain request: no probe, no ranges.
      expect(ranged, isEmpty);
      expect(await destination.readAsBytes(), body);
    });

    test('splits a large fresh download into ranged chunks', () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      final data = List<int>.generate(1000, (i) => i % 256);
      final ranged = <String>[];
      final progress = <int>[];
      final client = rangeCapable(data, ranged: ranged);

      await PatchDownloader(client, parallelThresholdBytes: 100).download(
        url,
        destination: destination,
        expectedSize: data.length,
        onProgress: (received, total) => progress.add(received),
      );

      expect(await destination.readAsBytes(), data);
      expect(File('${destination.path}.part').existsSync(), isFalse);
      expect(File('${destination.path}.part.parallel').existsSync(), isFalse);
      // One probe plus two chunks (1000 bytes / 2 MiB, floored to 2).
      expect(ranged.where((r) => r == 'bytes=0-0'), hasLength(1));
      expect(ranged.where((r) => r != 'bytes=0-0'), hasLength(2));
      expect(progress, isNotEmpty);
      for (var i = 1; i < progress.length; i++) {
        expect(progress[i], greaterThanOrEqualTo(progress[i - 1]));
      }
      expect(progress.last, data.length);
    });

    test('falls back to one stream when a chunk keeps failing', () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      final data = List<int>.generate(1000, (i) => i % 256);
      var fullRequests = 0;
      final client = MockClient((request) async {
        final range = request.headers['Range'];
        if (range == null) {
          fullRequests++;
          return http.Response.bytes(data, 200);
        }
        if (range == 'bytes=0-0') {
          return http.Response.bytes(
            data.sublist(0, 1),
            206,
            headers: {'content-range': 'bytes 0-0/${data.length}'},
          );
        }
        return http.Response('boom', 500);
      });

      await PatchDownloader(client, parallelThresholdBytes: 100).download(
        url,
        destination: destination,
        expectedSize: data.length,
        maxAttempts: 2,
        initialBackoff: const Duration(milliseconds: 1),
        maxBackoff: const Duration(milliseconds: 2),
      );

      expect(fullRequests, 1);
      expect(await destination.readAsBytes(), data);
      expect(File('${destination.path}.part.parallel').existsSync(), isFalse);
    });

    test('ignores a server that answers 200 to a ranged probe', () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      final data = List<int>.generate(1000, (i) => i % 256);
      final ranged = <String>[];
      final client = MockClient((request) async {
        final range = request.headers['Range'];
        if (range != null) ranged.add(range);
        return http.Response.bytes(data, 200);
      });

      await PatchDownloader(
        client,
        parallelThresholdBytes: 100,
      ).download(url, destination: destination, expectedSize: data.length);

      // Only the probe is ranged; the file arrives in one stream.
      expect(ranged, ['bytes=0-0']);
      expect(await destination.readAsBytes(), data);
    });

    test('never chunks when a resumable partial exists', () async {
      final dir = await tempDir();
      final destination = File('${dir.path}/patch.fptc');
      final data = List<int>.generate(1000, (i) => i % 256);
      await File('${destination.path}.part').writeAsBytes(data.sublist(0, 400));
      final ranged = <String>[];
      final client = MockClient((request) async {
        final range = request.headers['Range'];
        if (range != null) ranged.add(range);
        return http.Response.bytes(data.sublist(400), 206);
      });

      await PatchDownloader(
        client,
        parallelThresholdBytes: 100,
      ).download(url, destination: destination, expectedSize: data.length);

      expect(ranged, ['bytes=400-']);
      expect(await destination.readAsBytes(), data);
    });
  });

  group('backoffFor', () {
    test('grows, jitters and never exceeds the ceiling', () {
      final random = math.Random(7);
      final first = PatchDownloader.backoffFor(1, random: random);
      expect(first.inMilliseconds, inInclusiveRange(1500, 2500));

      final late = PatchDownloader.backoffFor(10, random: random);
      expect(late.inMilliseconds, inInclusiveRange(45000, 60000));
    });
  });

  group('rangeHeader', () {
    test('is null from zero and offset after it', () {
      expect(PatchDownloader.rangeHeader(0), isNull);
      expect(PatchDownloader.rangeHeader(400), 'bytes=400-');
    });
  });
}
