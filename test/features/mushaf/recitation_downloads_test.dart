import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/application/recitation_downloads.dart';
import 'package:khatwa/features/mushaf/data/recitation_audio_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';

/// A client that answers the catalog with JSON and every audio file with bytes.
class _FakeClient extends http.BaseClient {
  _FakeClient({required this.catalog});

  final Map<String, Object?> catalog;

  /// How many bytes every audio file answers with.
  static const int audioBytes = 5000;
  int audioRequests = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/audio_files')) {
      final body = utf8.encode(jsonEncode(catalog));
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        200,
        contentLength: body.length,
      );
    }
    audioRequests++;
    // Three chunks, so the writer really streams rather than slurps — and the
    // three add up to exactly the size the source reported.
    const perChunk = _FakeClient.audioBytes ~/ 3;
    final chunk = List<int>.filled(perChunk, 7);
    final last = List<int>.filled(_FakeClient.audioBytes - perChunk * 2, 7);
    return http.StreamedResponse(
      Stream<List<int>>.fromIterable(<List<int>>[chunk, chunk, last]),
      200,
      contentLength: _FakeClient.audioBytes,
    );
  }
}

/// A source that drops the connection half-way once, then answers a `Range`.
///
/// This is what a lost connection on a weak network looks like — the bytes that
/// landed stay in a `.part`, and the next attempt continues from them instead
/// of starting the surah again.
class _ResumingClient extends http.BaseClient {
  _ResumingClient({required this.catalog, required this.total});

  final Map<String, Object?> catalog;
  final int total;

  /// Every `Range` header this client was sent, in order.
  final List<String?> rangeHeaders = <String?>[];

  int _audioCalls = 0;

  /// Half the bytes, then the connection drops.
  static Stream<List<int>> _halfThenDropped(List<int> half) async* {
    yield half;
    throw StateError('dropped');
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.endsWith('/audio_files')) {
      final body = utf8.encode(jsonEncode(catalog));
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        200,
        contentLength: body.length,
      );
    }
    _audioCalls++;
    final range = request.headers['Range'];
    rangeHeaders.add(range);
    if (_audioCalls == 1) {
      // Half of the file, then the connection dies.
      final half = List<int>.filled(total ~/ 2, 7);
      return http.StreamedResponse(
        _halfThenDropped(half),
        200,
        contentLength: total,
      );
    }
    final from = int.parse(range!.split('=').last.split('-').first);
    final rest = List<int>.filled(total - from, 7);
    return http.StreamedResponse(
      Stream<List<int>>.value(rest),
      206,
      contentLength: rest.length,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // The sizes are the ones the fake source actually serves (_FakeClient):
  // a finished file is checked against its catalog's own `file_size` before it
  // is renamed into place, so a fixture that lied would fail every download.
  Map<String, Object?> catalogJson() => <String, Object?>{
    'audio_files': <Object?>[
      <String, Object?>{
        'chapter_id': 2,
        'audio_url': 'https://example.test/2.mp3',
        'file_size': _FakeClient.audioBytes,
        'duration': 40000,
      },
      <String, Object?>{
        'chapter_id': 1,
        'audio_url': 'https://example.test/1.mp3',
        'file_size': _FakeClient.audioBytes,
        'duration': 20000,
      },
      // A file with no URL is not something the app can fetch.
      <String, Object?>{'chapter_id': 3, 'file_size': 10},
    ],
  };

  group('the catalog', () {
    test('lists the surahs the reciter publishes, in order', () {
      final chapters = ChapterAudio.catalogFromJson(catalogJson())!;
      expect(chapters.map((chapter) => chapter.chapter), <int>[1, 2]);
      expect(chapters.first.bytes, _FakeClient.audioBytes);
      expect(chapters.first.duration, const Duration(seconds: 20));
    });

    test('answers nothing for a document with no audio', () {
      expect(ChapterAudio.catalogFromJson(const <String, Object?>{}), isNull);
      expect(
        ChapterAudio.catalogFromJson(<String, Object?>{
          'audio_files': <Object?>[],
        }),
        isNull,
      );
    });
  });

  group('the audio store', () {
    late Directory directory;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('khatwa_audio');
    });

    tearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    test('stores one surah whole, and leaves no part file behind', () async {
      final client = _FakeClient(catalog: catalogJson());
      final withClient = RecitationAudioStore(client: client, root: directory);
      final chapters = await withClient.catalog(7);
      await withClient.download(reciter: 7, chapter: chapters[1]);

      final file = await withClient.file(reciter: 7, chapter: 2);
      expect(file, isNotNull);
      expect(await file!.length(), 5000);
      expect(await withClient.has(reciter: 7, chapter: 1), isFalse);
      expect(await withClient.chaptersOn(7), 1);
      expect(await withClient.bytesOn(7), 5000);
      // The atomic rename is the promise: a killed download leaves a `.part`,
      // never a short file that looks finished.
      final leftovers = directory
          .listSync(recursive: true)
          .whereType<File>()
          .where((entry) => entry.path.endsWith('.part'));
      expect(leftovers, isEmpty);
    });

    test('a surah already on the phone is not fetched again', () async {
      final client = _FakeClient(catalog: catalogJson());
      final withClient = RecitationAudioStore(client: client, root: directory);
      final chapters = await withClient.catalog(7);
      await withClient.download(reciter: 7, chapter: chapters[1]);
      await withClient.download(reciter: 7, chapter: chapters[1]);
      expect(client.audioRequests, 1);
    });

    test('a stale catalogue size never blocks a surah', () async {
      // The source's own `file_size` is **not** the number of bytes it serves —
      // Al-Fātiḥa is catalogued at 839,808 against 793,327 served, and Āl
      // ʿImrān the other way round (measured 2026-12-17). Comparing the two
      // refused every surah after it had already been fetched, which is why
      // «تحميل القراء» downloaded nothing. Completeness is the transfer's
      // own business now; the catalogue's figure is only a label.
      final client = _FakeClient(catalog: catalogJson());
      final store = RecitationAudioStore(client: client, root: directory);
      final chapters = await store.catalog(7);
      final original = chapters[1];
      final mislabelled = ChapterAudio(
        chapter: original.chapter,
        url: original.url,
        bytes: original.bytes + 4096,
        duration: original.duration,
      );

      await store.download(reciter: 7, chapter: mislabelled);

      final file = await store.file(reciter: 7, chapter: original.chapter);
      expect(file, isNotNull);
      expect(await file!.length(), _FakeClient.audioBytes);
    });

    test('a connection lost half-way is resumed, not restarted', () async {
      const total = 5000;
      final catalog = <String, Object?>{
        'audio_files': <Object?>[
          <String, Object?>{
            'chapter_id': 2,
            'audio_url': 'https://example.test/2.mp3',
            'file_size': total,
            'duration': 40000,
          },
        ],
      };
      final client = _ResumingClient(catalog: catalog, total: total);
      final store = RecitationAudioStore(client: client, root: directory);
      final chapters = await store.catalog(7);

      await expectLater(
        store.download(reciter: 7, chapter: chapters.first),
        throwsA(isA<RecitationUnavailable>()),
      );
      // What landed is kept, as a part — that is what makes the next run cheap.
      final part = File('${directory.path}/7/2.mp3.part');
      expect(part.existsSync(), isTrue);
      expect(part.lengthSync(), total ~/ 2);

      await store.download(reciter: 7, chapter: chapters.first);

      // The second attempt asked for the rest, and only the rest.
      expect(client.rangeHeaders, <String?>[null, 'bytes=${total ~/ 2}-']);
      final file = await store.file(reciter: 7, chapter: 2);
      expect(file, isNotNull);
      expect(await file!.length(), total);
      expect(part.existsSync(), isFalse);
    });

    test('deleting a reciter removes everything of his', () async {
      final client = _FakeClient(catalog: catalogJson());
      final withClient = RecitationAudioStore(client: client, root: directory);
      final chapters = await withClient.catalog(7);
      for (final chapter in chapters) {
        await withClient.download(reciter: 7, chapter: chapter);
      }
      expect(await withClient.chaptersOn(7), 2);

      await withClient.delete(7);

      expect(await withClient.chaptersOn(7), 0);
      expect(await withClient.bytesOn(7), 0);
      expect(await withClient.file(reciter: 7, chapter: 1), isNull);
    });

    test('a reciter is never mixed with another', () async {
      final client = _FakeClient(catalog: catalogJson());
      final withClient = RecitationAudioStore(client: client, root: directory);
      final chapters = await withClient.catalog(7);
      await withClient.download(reciter: 7, chapter: chapters.first);
      expect(await withClient.has(reciter: 3, chapter: 1), isFalse);
    });

    test('an unreadable store still answers honestly', () async {
      final withClient = RecitationAudioStore(
        root: Directory('${directory.path}/does-not-exist/and-cannot-be-made'),
      );
      expect(await withClient.chaptersOn(7), 0);
      expect(await withClient.bytesOn(7), 0);
    });
  });

  group('the sizes', () {
    test('are said the way a member reads one', () {
      expect(
        recitationSize(320 * 1024 * 1024, megabyte: 'MB', gigabyte: 'GB'),
        '320 MB',
      );
      expect(
        recitationSize(1643 * 1024 * 1024, megabyte: 'MB', gigabyte: 'GB'),
        '1.6 GB',
      );
      expect(recitationSize(0, megabyte: 'م.ب', gigabyte: 'ج.ب'), '0.0 م.ب');
    });
  });

  group('the download state', () {
    test('counts a reciter done only when every surah is here', () {
      final reciter = kReciters.first;
      expect(
        ReciterDownload(reciter: reciter, chapters: 113).complete,
        isFalse,
      );
      expect(ReciterDownload(reciter: reciter, chapters: 114).complete, isTrue);
    });

    test('counts surahs, with the one in flight adding its own share', () {
      final reciter = kReciters.first;
      // Nothing to show until the catalogue says how many surahs there are.
      expect(ReciterDownload(reciter: reciter).progress, isNull);
      expect(ReciterDownload(reciter: reciter, chaptersTotal: 4).progress, 0);
      // Two surahs done, and the third half fetched.
      expect(
        ReciterDownload(
          reciter: reciter,
          chapters: 2,
          chaptersTotal: 4,
          chapterFraction: 0.5,
        ).progress,
        0.625,
      );
      // A finished download reads exactly 1 — which a byte total taken from the
      // source's own catalogue could not promise: its figures do not match the
      // bytes it serves, so the bar used to stop short of the end.
      expect(
        ReciterDownload(
          reciter: reciter,
          chapters: 114,
          chaptersTotal: 114,
        ).progress,
        1,
      );
    });
  });
}
