import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/prayer/data/adhan_scheduler.dart';
import 'package:khatwa/features/prayer/data/voice_store.dart';

class _FakeClient extends http.BaseClient {
  _FakeClient(this.handler);

  final Future<http.StreamedResponse> Function(http.BaseRequest request)
  handler;
  final List<http.BaseRequest> requests = <http.BaseRequest>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    requests.add(request);
    return handler(request);
  }
}

void main() {
  late Directory temp;
  late http.Client client;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('khatwa_voices_test_');
  });

  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } on Object {
      // Best-effort cleanup.
    }
  });

  AdhanVoiceStore store({
    required http.Client Function() clientFactory,
    int maxAttempts = 1,
  }) => AdhanVoiceStore(
    clientFactory: clientFactory,
    directoryProvider: () async => temp,
    maxAttempts: maxAttempts,
    retryDelay: Duration.zero,
  );

  test('not started -> downloading -> stored, and a stored voice is never '
      'downloaded again', () async {
    final fake = _FakeClient((request) async {
      final controller = StreamController<List<int>>();
      scheduleMicrotask(() {
        controller.add(List<int>.filled(100, 1));
        unawaited(controller.close());
      });
      return http.StreamedResponse(
        controller.stream,
        200,
        headers: {'content-length': '100'},
      );
    });
    client = fake;
    final voiceStore = store(clientFactory: () => client);
    final downloads = AdhanVoiceDownloads(store: voiceStore);
    final seen = <VoiceDownloadPhase>[];
    downloads.addListener(() {
      final phase = downloads.statusOf('makkah').phase;
      if (seen.isEmpty || seen.last != phase) seen.add(phase);
    });

    expect(downloads.statusOf('makkah').phase, VoiceDownloadPhase.notStarted);
    await downloads.load();
    expect(downloads.statusOf('makkah').phase, VoiceDownloadPhase.notStarted);
    expect(await downloads.download('makkah'), isTrue);
    expect(downloads.isStored('makkah'), isTrue);
    expect(seen, [
      VoiceDownloadPhase.notStarted,
      VoiceDownloadPhase.downloading,
      VoiceDownloadPhase.stored,
    ]);
    expect(fake.requests, hasLength(1));

    // Same manager: stored means no network.
    expect(await downloads.download('makkah'), isTrue);
    expect(fake.requests, hasLength(1));

    // Next open: a fresh manager reads the file and still never re-downloads.
    final nextOpen = AdhanVoiceDownloads(store: voiceStore);
    await nextOpen.load();
    expect(nextOpen.isStored('makkah'), isTrue);
    expect(await nextOpen.download('makkah'), isTrue);
    expect(fake.requests, hasLength(1));
  });

  test(
    'a killed transfer keeps the part and resumes with HTTP Range',
    () async {
      final fake = _FakeClient((request) async {
        final range = request.headers['Range'] ?? request.headers['range'];
        if (range == 'bytes=40-') {
          final controller = StreamController<List<int>>();
          scheduleMicrotask(() {
            controller.add(List<int>.filled(60, 2));
            unawaited(controller.close());
          });
          return http.StreamedResponse(
            controller.stream,
            206,
            headers: {'content-length': '60'},
          );
        }
        final controller = StreamController<List<int>>();
        scheduleMicrotask(() {
          controller
            ..add(List<int>.filled(40, 1))
            ..addError(const SocketException('connection dropped'));
          unawaited(controller.close());
        });
        return http.StreamedResponse(
          controller.stream,
          200,
          headers: {'content-length': '100'},
        );
      });
      client = fake;

      final first = AdhanVoiceDownloads(
        store: store(clientFactory: () => client),
      );
      await first.load();
      expect(await first.download('makkah'), isFalse);
      expect(first.statusOf('makkah').phase, VoiceDownloadPhase.failed);

      final part = File('${temp.path}/adhan_voices/makkah.ogg.part');
      expect(part.existsSync(), isTrue);
      expect(part.lengthSync(), 40);

      // Next open sees the failed state, asks again, and resumes from byte 40.
      final second = AdhanVoiceDownloads(
        store: store(clientFactory: () => client, maxAttempts: 2),
      );
      await second.load();
      expect(await second.download('makkah'), isTrue);
      expect(second.isStored('makkah'), isTrue);
      expect(fake.requests, hasLength(2));
      expect(
        fake.requests[1].headers['Range'] ?? fake.requests[1].headers['range'],
        'bytes=40-',
      );
      final file = File('${temp.path}/adhan_voices/makkah.ogg');
      expect(file.existsSync(), isTrue);
      expect(file.lengthSync(), 100);
      expect(part.existsSync(), isFalse);
    },
  );

  test('fallback sound is used until the voice is stored', () async {
    final voiceStore = store(
      clientFactory: () => _FakeClient((request) async {
        return http.StreamedResponse(
          Stream<List<int>>.value(List<int>.filled(10, 1)),
          200,
          headers: {'content-length': '10'},
        );
      }),
    );
    expect(await voiceStore.downloadedFile('makkah'), isNull);
    expect(
      RepoAdhanScheduler.adhanUsesFallbackSound(
        fullScreen: true,
        voiceStored: false,
      ),
      isTrue,
    );
    // Reminders never use the alarm sound.
    expect(
      RepoAdhanScheduler.adhanUsesFallbackSound(
        fullScreen: false,
        voiceStored: false,
      ),
      isFalse,
    );

    final downloads = AdhanVoiceDownloads(store: voiceStore);
    expect(await downloads.download('makkah'), isTrue);
    expect(await voiceStore.downloadedFile('makkah'), isNotNull);
    expect(
      RepoAdhanScheduler.adhanUsesFallbackSound(
        fullScreen: true,
        voiceStored: true,
      ),
      isFalse,
    );
  });
}
