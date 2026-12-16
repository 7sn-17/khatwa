import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';

/// A store that installs instantly, so the sweep's *order* can be asserted.
class _FakeStore implements QcfChunkSource {
  _FakeStore({Set<int>? installed}) : installed = installed ?? <int>{};

  final Set<int> installed;
  final List<int> order = <int>[];
  final Map<int, int> attempts = <int, int>{};
  final Set<int> failFor = <int>{};
  int bytes = 0;

  @override
  bool hasPage(int page) => installed.contains(page);

  @override
  Future<QcfChunkResult> install(int page) async {
    attempts[page] = (attempts[page] ?? 0) + 1;
    order.add(page);
    if (failFor.contains(page)) {
      return const QcfChunkResult.failed(QcfChunkFailure.offline);
    }
    installed.add(page);
    bytes += 1000;
    return const QcfChunkResult.saved();
  }

  @override
  QcfPackStats stats() => QcfPackStats(
    installed: installed.length,
    total: kQcfPageCount,
    bytes: bytes,
  );
}

Future<void> _settle(QcfDownloader downloader) async {
  for (var i = 0; i < 20000 && !downloader.isComplete; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test('the wird is fetched before the sweep reaches those pages', () async {
    final store = _FakeStore();
    final downloader = QcfDownloader(store)
      ..hint(<int>[300, 301], priority: QcfDownloader.priorityWird);
    downloader.start();
    await _settle(downloader);

    expect(store.order.take(3), containsAll(<int>[300, 301]));
    expect(store.order.first, 300);
    expect(downloader.isComplete, isTrue);
    downloader.dispose();
  });

  test('the page on screen pre-empts even the wird', () async {
    final store = _FakeStore();
    final downloader = QcfDownloader(store)
      ..hint(<int>[10, 11], priority: QcfDownloader.priorityWird)
      ..request(500);
    downloader.start();
    await _settle(downloader);

    expect(store.order.first, 500);
    downloader.dispose();
  });

  test('a page already on the phone is never fetched again', () async {
    final store = _FakeStore(installed: <int>{1, 2, 3, 4, 5});
    final downloader = QcfDownloader(store)..start();
    await _settle(downloader);

    for (final page in <int>[1, 2, 3, 4, 5]) {
      expect(store.attempts.containsKey(page), isFalse);
    }
    expect(downloader.isComplete, isTrue);
    downloader.dispose();
  });

  test('the sweep stops when every font is stored', () async {
    final store = _FakeStore(
      installed: <int>{for (var p = 1; p <= kQcfPageCount; p++) p},
    );
    final downloader = QcfDownloader(store)..start();
    await Future<void>.delayed(Duration.zero);

    expect(downloader.isComplete, isTrue);
    expect(store.order, isEmpty);
    expect(downloader.stats.percent, 100);
    downloader.dispose();
  });

  test('stats report the store, and percent is out of 100', () {
    final store = _FakeStore(installed: <int>{1, 2, 3});
    final downloader = QcfDownloader(store);
    expect(downloader.stats.installed, 3);
    expect(downloader.stats.percent, (3 * 100) ~/ kQcfPageCount);
    downloader.dispose();
  });

  test('fetchNow installs one page and clears its failure', () async {
    final store = _FakeStore();
    final downloader = QcfDownloader(store);
    final result = await downloader.fetchNow(42);
    expect(result.isSaved, isTrue);
    expect(store.order, <int>[42]);
    expect(downloader.failureFor(42), isNull);
    downloader.dispose();
  });

  test('a failing chunk is recorded and retried later', () async {
    final store = _FakeStore()..failFor.add(7);
    final downloader = QcfDownloader(store);
    final result = await downloader.fetchNow(7);
    expect(result.isSaved, isFalse);
    expect(downloader.failureFor(7), QcfChunkFailure.offline);
    expect(store.attempts[7], 1);
    downloader.dispose();
  });

  test('a page number outside 1..604 is clamped', () async {
    final store = _FakeStore();
    final downloader = QcfDownloader(store);
    await downloader.fetchNow(0);
    await downloader.fetchNow(9999);
    expect(store.order, <int>[1, kQcfPageCount]);
    downloader.dispose();
  });
}
