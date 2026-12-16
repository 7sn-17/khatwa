import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_download_service.dart';
import 'package:khatwa/features/mushaf/data/qcf_downloader.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';
import 'package:khatwa/features/mushaf/data/qcf_pack_store.dart';

/// A store that installs instantly, so the sweep finishes within a test.
class _FakeStore implements QcfChunkSource {
  _FakeStore({Set<int>? installed}) : installed = installed ?? <int>{};

  final Set<int> installed;
  int bytes = 0;

  @override
  bool hasPage(int page) => installed.contains(page);

  @override
  Future<QcfChunkResult> install(int page) async {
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

/// Records what the sweep asked the notification to do.
class _RecordingHost implements QcfServiceHost {
  final List<String> calls = <String>[];
  int starts = 0;
  int stops = 0;
  bool live = false;
  int progress = -1;
  String? text;

  @override
  Future<void> start({
    required String title,
    required String text,
    required int progress,
  }) async {
    calls.add('start');
    starts++;
    live = true;
    this.progress = progress;
    this.text = text;
  }

  @override
  Future<bool> update({required int progress, String? text}) async {
    calls.add('update');
    this.progress = progress;
    if (text != null) this.text = text;
    return live;
  }

  @override
  Future<void> stop() async {
    calls.add('stop');
    stops++;
    live = false;
  }
}

Future<void> _settle(QcfDownloader downloader) async {
  for (var i = 0; i < 20000 && !downloader.isComplete; i++) {
    await Future<void>.delayed(Duration.zero);
  }
  // Let the notification's own async call chain drain.
  for (var i = 0; i < 200; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  test(
    'the sweep raises the notification once and takes it down at the end',
    () async {
      final downloader = QcfDownloader(_FakeStore());
      final host = _RecordingHost();
      final notifier = QcfServiceNotifier(downloader: downloader, host: host);

      downloader.start();
      await _settle(downloader);

      expect(host.starts, 1);
      expect(host.stops, 1);
      expect(host.live, isFalse);
      expect(host.calls.first, 'update');
      expect(host.calls, contains('start'));
      expect(host.calls.last, 'stop');
      expect(host.progress, greaterThanOrEqualTo(99));
      expect(host.text, contains('$kQcfPageCount'));

      notifier.dispose();
      downloader.dispose();
    },
  );

  test('a sweep that starts already complete raises nothing', () async {
    final downloader = QcfDownloader(
      _FakeStore(installed: <int>{for (var p = 1; p <= kQcfPageCount; p++) p}),
    );
    final host = _RecordingHost();
    final notifier = QcfServiceNotifier(downloader: downloader, host: host);

    downloader.start();
    await _settle(downloader);

    expect(host.calls, isEmpty);
    notifier.dispose();
    downloader.dispose();
  });

  test('a disposed notifier stops talking to the service', () async {
    final downloader = QcfDownloader(_FakeStore());
    final host = _RecordingHost();
    QcfServiceNotifier(downloader: downloader, host: host).dispose();

    downloader.start();
    await _settle(downloader);

    expect(host.calls, isEmpty);
    downloader.dispose();
  });
}
