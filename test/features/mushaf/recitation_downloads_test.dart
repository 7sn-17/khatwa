import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:khatwa/features/mushaf/application/recitation_downloads.dart';
import 'package:khatwa/features/mushaf/data/recitation_audio_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, Object?> catalogJson() => <String, Object?>{
    'audio_files': <Object?>[
      <String, Object?>{
        'chapter_id': 2,
        'audio_url': 'https://example.test/2.mp3',
        'file_size': 3000,
        'duration': 40000,
      },
      <String, Object?>{
        'chapter_id': 1,
        'audio_url': 'https://example.test/1.mp3',
        'file_size': 1000,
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
      expect(chapters.first.bytes, 1000);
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

    test('says how far along it is only when the total is known', () {
      final reciter = kReciters.first;
      expect(ReciterDownload(reciter: reciter).progress, isNull);
      expect(
        ReciterDownload(reciter: reciter, bytes: 50, totalBytes: 100).progress,
        0.5,
      );
    });
  });
}
