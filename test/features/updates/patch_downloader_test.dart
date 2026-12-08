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
      if (await dir.exists()) await dir.delete(recursive: true);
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
    expect(await File('${destination.path}.part').exists(), isFalse);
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
    expect(await File('${destination.path}.part').exists(), isTrue);
  });

  group('backoffFor', () {
    test('grows, jitters and never exceeds the ceiling', () {
      final random = math.Random(7);
      final first = PatchDownloader.backoffFor(
        1,
        initial: const Duration(seconds: 2),
        max: const Duration(seconds: 60),
        random: random,
      );
      expect(first.inMilliseconds, inInclusiveRange(1500, 2500));

      final late = PatchDownloader.backoffFor(
        10,
        initial: const Duration(seconds: 2),
        max: const Duration(seconds: 60),
        random: random,
      );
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
