import 'package:flutter/foundation.dart';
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
  bool paused = false;
  int progress = -1;
  String? text;

  /// The callbacks the service listens for, so a test can play the member.
  VoidCallback? onPause;
  VoidCallback? onResume;
  VoidCallback? onCancel;

  @override
  Future<void> start({
    required String title,
    required String text,
    required int progress,
    required bool paused,
  }) async {
    calls.add('start');
    starts++;
    live = true;
    this.progress = progress;
    this.text = text;
    this.paused = paused;
  }

  @override
  Future<bool> update({
    required int progress,
    String? text,
    required bool paused,
  }) async {
    calls.add('update');
    this.progress = progress;
    this.paused = paused;
    if (text != null) this.text = text;
    return live;
  }

  @override
  void listen({
    required VoidCallback onPause,
    required VoidCallback onResume,
    required VoidCallback onCancel,
  }) {
    this.onPause = onPause;
    this.onResume = onResume;
    this.onCancel = onCancel;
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

  test('the shade can hold the sweep and let it go again', () async {
    final downloader = QcfDownloader(_FakeStore());
    final host = _RecordingHost();
    final notifier = QcfServiceNotifier(downloader: downloader, host: host);

    downloader.start();
    await Future<void>.delayed(Duration.zero);
    // The member taps «إيقاف مؤقت» in the shade.
    host.onPause?.call();
    await _settle(downloader);

    // The notification is still up — a held sweep is a state, not an end —
    // and it now carries the paused wording.
    expect(host.live, isTrue);
    expect(host.stops, 0);
    expect(host.paused, isTrue);
    expect(downloader.running.value, isFalse);
    expect(downloader.paused.value, isTrue);

    // «متابعة» carries on from the same page.
    host.onResume?.call();
    await _settle(downloader);

    expect(downloader.isComplete, isTrue);
    expect(host.stops, 1);
    notifier.dispose();
    downloader.dispose();
  });

  test('the shade can cancel the sweep outright', () async {
    final downloader = QcfDownloader(_FakeStore());
    final host = _RecordingHost();
    final notifier = QcfServiceNotifier(downloader: downloader, host: host);

    downloader.start();
    await Future<void>.delayed(Duration.zero);
    host.onCancel?.call();
    await _settle(downloader);

    // Cancelled: the queue stops, the notification goes, and nothing about it
    // stays latched — a later start works from what is on the disk.
    expect(host.live, isFalse);
    expect(downloader.running.value, isFalse);
    expect(downloader.paused.value, isFalse);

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
