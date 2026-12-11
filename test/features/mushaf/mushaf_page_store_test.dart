import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';

/// A client whose answers the test writes by hand, and which records the range
/// header of every request so a resume can be proven.
class _ScriptedClient extends http.BaseClient {
  _ScriptedClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;
  final List<String?> ranges = <String?>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    ranges.add(request.headers[HttpHeaders.rangeHeader]);
    return handler(request);
  }
}

/// A structurally complete PNG of [size] bytes: the signature, filler, and the
/// `IEND` terminator — which is exactly what the store verifies before it puts
/// a file in place.
Uint8List pngFixture({int size = 5000}) => Uint8List.fromList(<int>[
  ...MushafPageStore.pngSignature,
  ...List<int>.filled(size - 20, 7),
  0,
  0,
  0,
  0,
  ...MushafPageStore.pngEnd,
]);

http.StreamedResponse answer(Uint8List bytes, {int status = 200}) =>
    http.StreamedResponse(Stream<List<int>>.value(bytes), status);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mushaf-store-test');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  test('every page has its own stable URL', () {
    const base = 'https://raw.githubusercontent.com/maknon/Quran/main';
    expect(MushafPageStore.urlFor(1), '$base/pages-hafs/1.png');
    expect(MushafPageStore.urlFor(604), endsWith('/604.png'));
    expect(MushafPageStore.urlFor(293), contains('/293.png'));
  });

  test('a downloaded page is saved once and then served from disk', () async {
    final client = _ScriptedClient((_) async => answer(pngFixture()));
    final store = MushafPageStore(directory, client: client);

    expect(store.hasPage(7), isFalse);
    final result = await store.download(7);
    expect(result.isSaved, isTrue);
    expect(store.hasPage(7), isTrue);
    expect(store.fileFor(7).lengthSync(), 5000);
    expect(client.ranges, hasLength(1));
    expect(client.ranges.single, isNull);

    // Never downloaded twice — not by the next open, not ever.
    final again = await store.download(7);
    expect(again.isSaved, isTrue);
    expect(client.ranges, hasLength(1));
  });

  test('a dropped download resumes from where it stopped', () async {
    final complete = pngFixture();
    final half = Uint8List.sublistView(complete, 0, 1000);
    var calls = 0;
    final client = _ScriptedClient((request) async {
      calls++;
      if (calls == 1) {
        // Half the page, then the connection drops mid-stream. A *dropped*
        // stream is what leaves a resumable `.part` file behind (a stream that
        // simply ends early is a truncated answer, and is started over).
        final controller = StreamController<List<int>>();
        controller.add(half);
        scheduleMicrotask(() {
          controller.addError(const SocketException('dropped'));
          unawaited(controller.close());
        });
        return http.StreamedResponse(controller.stream, 200);
      }
      return answer(Uint8List.sublistView(complete, 1000), status: 206);
    });
    final store = MushafPageStore(directory, client: client);

    final result = await store.download(7);
    expect(result.isSaved, isTrue);
    expect(store.hasPage(7), isTrue);
    expect(calls, 2);
    // The second request asked for the rest of the file rather than starting
    // over: that is the whole point of the `.part` file.
    expect(client.ranges.last, 'bytes=1000-');
    expect(store.fileFor(7).lengthSync(), complete.length);
  });

  test('a corrupt answer is discarded, never shown', () async {
    // A whole 200 answer with no IEND terminator: not a page.
    final truncated = Uint8List.fromList(<int>[
      ...MushafPageStore.pngSignature,
      ...List<int>.filled(2000, 3),
    ]);
    final client = _ScriptedClient((_) async => answer(truncated));
    final store = MushafPageStore(directory, client: client);

    final result = await store.download(7, maxAttempts: 2);
    expect(result.isSaved, isFalse);
    // A server that answers, but not with the page: never blamed on the user.
    expect(result.failure, MushafDownloadFailure.unavailable);
    expect(store.hasPage(7), isFalse);
    expect(File('${directory.path}/7.png').existsSync(), isFalse);
    expect(File('${directory.path}/7.png.part').existsSync(), isFalse);
  });

  test('a server error is reported as unavailable, never as offline', () async {
    final client = _ScriptedClient(
      (_) async => answer(Uint8List(0), status: 404),
    );
    final store = MushafPageStore(directory, client: client);

    final result = await store.download(7, maxAttempts: 1);
    expect(result.failure, MushafDownloadFailure.unavailable);
  });

  test('a page smaller than a real scan is not a page', () async {
    final client = _ScriptedClient((_) async => answer(pngFixture(size: 100)));
    final store = MushafPageStore(directory, client: client);

    final result = await store.download(7, maxAttempts: 1);
    expect(result.isSaved, isFalse);
    expect(result.failure, MushafDownloadFailure.unavailable);
    expect(store.hasPage(7), isFalse);
  });

  test('stats count what is on the phone', () async {
    final client = _ScriptedClient((_) async => answer(pngFixture()));
    final store = MushafPageStore(directory, client: client);

    expect(store.stats().cachedPages, 0);
    expect(store.stats().bytes, 0);

    await store.download(1);
    await store.download(2);
    final stats = store.stats();
    expect(stats.cachedPages, 2);
    expect(stats.bytes, 10000);
    expect(stats.readableSize, '9.8 KB');
  });

  test('discard removes a file the reader could not decode', () async {
    final client = _ScriptedClient((_) async => answer(pngFixture()));
    final store = MushafPageStore(directory, client: client);
    await store.download(7);
    expect(store.hasPage(7), isTrue);

    store.discard(7);
    expect(store.hasPage(7), isFalse);
    expect(store.fileFor(7).existsSync(), isFalse);
  });
}
