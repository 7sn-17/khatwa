import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';

/// The recitation's data: the document the source publishes, what it means, and
/// what is kept on the phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// One surah's document, in the source's own shape.
  ///
  /// `[4]` is a **bare word entry** — a word the alignment placed without a
  /// window of its own. It is part of the real data, so it is part of the
  /// fixture, and it must never become an invented interval.
  String document({bool wordWindows = true}) => jsonEncode(<String, Object?>{
    'audio_files': <Map<String, Object?>>[
      <String, Object?>{
        'audio_url': 'https://example.test/qdc/reciter/1.mp3',
        'duration': 46000,
        'verse_timings': <Map<String, Object?>>[
          <String, Object?>{
            'verse_key': '1:1',
            'timestamp_from': 0,
            'timestamp_to': 5840,
            'segments': wordWindows
                ? <List<int>>[
                    <int>[1, 0, 580],
                    <int>[2, 580, 1409],
                    <int>[3, 1409, 2502],
                    <int>[4],
                    <int>[4, 2502, 5840],
                  ]
                : <List<int>>[],
          },
          <String, Object?>{
            'verse_key': '1:2',
            'timestamp_from': 5900,
            'timestamp_to': 11550,
            'segments': <List<int>>[],
          },
        ],
      },
    ],
  });

  group('the timings document', () {
    test('carries the audio and every ayah with its words', () {
      final timings = RecitationTimings.fromJson(
        jsonDecode(document()) as Map<String, Object?>,
      )!;
      expect(timings.audioUrl, 'https://example.test/qdc/reciter/1.mp3');
      expect(timings.duration, const Duration(milliseconds: 46000));
      expect(timings.verses, hasLength(2));
      expect(timings.verses.first.location, '1:1');
      expect(timings.verses.first.start, Duration.zero);
      expect(timings.verses.first.end, const Duration(milliseconds: 5840));
      // Four windows; the bare index carries no interval and is dropped
      // rather than invented.
      expect(timings.verses.first.words, hasLength(4));
      expect(timings.verses.first.words.map((word) => word.word), <int>[
        0,
        1,
        2,
        3,
      ]);
    });

    test('a document with no audio is no recitation, not a failure', () {
      expect(
        RecitationTimings.fromJson(<String, Object?>{
          'audio_files': <Object?>[],
        }),
        isNull,
      );
      expect(RecitationTimings.fromJson(const <String, Object?>{}), isNull);
    });

    test('a position marks the ayah and the word being recited', () {
      final timings = RecitationTimings.fromJson(
        jsonDecode(document()) as Map<String, Object?>,
      )!;
      // 600 ms is inside the second word's window (580-1409).
      const t = Duration(milliseconds: 600);
      expect(timings.verseAt(t)?.location, '1:1');
      expect(timings.verseAt(t)?.wordAt(t), 1);
      const later = Duration(milliseconds: 3000);
      expect(timings.verseAt(later)?.wordAt(later), 3);
      // In the silence between two ayahs the one that just passed keeps the
      // mark, so the highlight never blinks off.
      const between = Duration(milliseconds: 5845);
      expect(timings.verseAt(between)?.location, '1:1');
      // And past the last ayah it is the last ayah again.
      expect(
        timings.verseAt(const Duration(milliseconds: 30000))?.location,
        '1:2',
      );
    });

    test('a reciter with no word windows marks the whole ayah', () {
      final timings = RecitationTimings.fromJson(
        jsonDecode(document(wordWindows: false)) as Map<String, Object?>,
      )!;
      expect(timings.verses.first.words, isEmpty);
      expect(
        timings.verses.first.wordAt(const Duration(milliseconds: 600)),
        isNull,
      );
    });

    test('the source URL asks for one surah with its segments', () {
      expect(
        RecitationSource.timingsUri(reciter: 7, chapter: 2).toString(),
        contains('/reciters/7/audio_files?chapter=2&segments=true'),
      );
    });
  });

  group('the reciters', () {
    test('are twelve, each with its own id', () {
      expect(kReciters, hasLength(12));
      expect(kReciters.map((reciter) => reciter.id).toSet(), hasLength(12));
      for (final reciter in kReciters) {
        expect(reciter.name.trim(), isNotEmpty);
      }
    });

    test('say which ones carry word timings', () {
      final without = kReciters.where((reciter) => !reciter.wordTimings);
      expect(without, hasLength(1));
      expect(without.single.id, 11);
    });

    test('a stored choice that no longer exists falls back to the default', () {
      expect(reciterById(999).id, kDefaultReciterId);
      expect(reciterById(null).id, kDefaultReciterId);
      expect(reciterById(4).id, 4);
    });

    test('a style is named beside the reciter, never instead of him', () {
      final baset = kReciters.firstWhere((reciter) => reciter.id == 1);
      expect(baset.label, contains(baset.name));
      expect(baset.label, contains('مجوّد'));
      final afasy = kReciters.firstWhere((reciter) => reciter.id == 7);
      expect(afasy.label, afasy.name);
    });
  });

  group('the store', () {
    late Directory directory;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('khatwa_recitation');
    });

    tearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });

    test('reads a surah once and keeps it in memory', () async {
      var requests = 0;
      final store = RecitationStore(
        cacheDir: directory,
        client: MockClient((request) async {
          requests++;
          return http.Response(document(), 200);
        }),
      );

      final first = await store.timings(reciter: 7, chapter: 1);
      final second = await store.timings(reciter: 7, chapter: 1);

      expect(requests, 1);
      expect(identical(first, second), isTrue);
      expect(store.cached(reciter: 7, chapter: 1), isNotNull);
    });

    test('a surah already on the phone plays with no connection', () async {
      final online = RecitationStore(
        cacheDir: directory,
        client: MockClient((request) async => http.Response(document(), 200)),
      );
      await online.timings(reciter: 7, chapter: 1);

      // A second process: nothing in memory, and nothing reachable.
      final offline = RecitationStore(
        cacheDir: directory,
        client: MockClient((request) async => throw const SocketException('')),
      );
      final timings = await offline.timings(reciter: 7, chapter: 1);
      expect(timings.verses, hasLength(2));
    });

    test('an unreachable source is one typed failure', () async {
      final store = RecitationStore(
        cacheDir: directory,
        client: MockClient((request) async => throw const SocketException('')),
      );
      await expectLater(
        store.timings(reciter: 7, chapter: 2),
        throwsA(
          isA<RecitationUnavailable>().having(
            (error) => error.reason,
            'reason',
            'offline',
          ),
        ),
      );
    });

    test('a refused answer is a failure, not an empty recitation', () async {
      final store = RecitationStore(
        cacheDir: directory,
        client: MockClient((request) async => http.Response('nope', 503)),
      );
      await expectLater(
        store.timings(reciter: 7, chapter: 2),
        throwsA(isA<RecitationUnavailable>()),
      );
    });
  });
}
