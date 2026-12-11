import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/mushaf_downloader.dart';
import 'package:khatwa/features/mushaf/data/mushaf_page_store.dart';

Uint8List get _page => Uint8List.fromList(<int>[
  ...MushafPageStore.pngSignature,
  ...List<int>.filled(5000 - 20, 7),
  0,
  0,
  0,
  0,
  ...MushafPageStore.pngEnd,
]);

/// A store that records which pages it was asked for, and can be told to fail
/// the way a lost connection does.
class _RecordingStore extends MushafPageStore {
  _RecordingStore(super.directory, {this.failure});

  final MushafDownloadFailure? failure;
  final List<int> asked = <int>[];

  @override
  Future<MushafPageDownload> download(int page, {int maxAttempts = 3}) async {
    asked.add(page);
    final failure = this.failure;
    if (failure != null) return MushafPageDownload.failed(failure);
    final file = fileFor(page)..writeAsBytesSync(_page, flush: true);
    return MushafPageDownload.saved(file);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('mushaf-download-test');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  /// Lets the sweep run a few times without waiting on anything real.
  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));

  test('the page on screen pre-empts the sweep', () async {
    final store = _RecordingStore(directory);
    final downloader = MushafDownloader(store);
    addTearDown(downloader.dispose);

    downloader.request(400);
    await settle();

    expect(store.asked.first, 400);
    // The sweep fills the rest of the slots, in page order.
    expect(store.asked.take(MushafDownloader.maxConcurrent), <int>[400, 1, 2]);
  });

  test('today\'s wird pages come next, in their own order', () async {
    final store = _RecordingStore(directory);
    final downloader = MushafDownloader(store);
    addTearDown(downloader.dispose);

    downloader
      ..request(400)
      ..hint(<int>[5, 3], priority: MushafDownloader.priorityWird);
    await settle();

    expect(store.asked.take(3), <int>[400, 5, 3]);
  });

  test('a lost connection is reported, and is not hammered', () async {
    final store = _RecordingStore(
      directory,
      failure: MushafDownloadFailure.offline,
    );
    final downloader = MushafDownloader(store);
    addTearDown(downloader.dispose);

    downloader.request(1);
    await settle();

    expect(downloader.failureFor(1), MushafDownloadFailure.offline);
    expect(store.asked, hasLength(MushafDownloader.maxConcurrent));
    // A failed page waits out its penalty instead of retrying at once.
    await settle();
    expect(store.asked, hasLength(MushafDownloader.maxConcurrent));
  });

  test(
    'a server that answers with an error is never shown to the user',
    () async {
      final store = _RecordingStore(
        directory,
        failure: MushafDownloadFailure.unavailable,
      );
      final downloader = MushafDownloader(store);
      addTearDown(downloader.dispose);

      downloader.request(1);
      await settle();

      expect(downloader.failureFor(1), isNull);
    },
  );

  test('a saved page is taken off the queue and counted', () async {
    // Everything except three pages is already on the phone.
    final store = _RecordingStore(directory);
    for (var page = 4; page <= 604; page++) {
      store.fileFor(page).writeAsBytesSync(_page, flush: true);
    }
    final downloader = MushafDownloader(store);
    addTearDown(downloader.dispose);

    expect(downloader.isComplete, isFalse);
    expect(downloader.stats.cachedPages, 601);

    downloader.start();
    await settle();

    expect(store.asked.toSet(), <int>{1, 2, 3});
    expect(downloader.isComplete, isTrue);
    expect(downloader.stats.cachedPages, 604);
    expect(downloader.stats.bytes, 604 * _page.length);
  });

  test('a page on the phone is never asked for', () async {
    final store = _RecordingStore(directory);
    store.fileFor(9).writeAsBytesSync(_page, flush: true);
    final downloader = MushafDownloader(store);
    addTearDown(downloader.dispose);

    downloader.request(9);
    await settle();

    expect(store.asked, isNot(contains(9)));
  });
}
