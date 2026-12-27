import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/features/mushaf/data/midad_source.dart';
import 'package:khatwa/features/mushaf/data/recitation_audio_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';

String _midadPage(List<(String, String)> entries) {
  final data = <String, Object?>{
    'props': <String, Object?>{
      'data': <String, Object?>{
        'entries': <String, Object?>{
          'data': <Object?>[
            for (final (chapter, url) in entries)
              <String, Object?>{
                'chapters': <Object?>[
                  <String, Object?>{'id': chapter},
                ],
                'resources': <Object?>[
                  <String, Object?>{'path': url},
                ],
              },
          ],
        },
      },
    },
  };
  return '<!doctype html><script data-page="app" '
      'type="application/json">${jsonEncode(data)}</script>';
}

/// The recitation's data: the document the source publishes, what it means, and
/// what is kept on the phone.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(MidadSource.clearCache);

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

    test('MP3Quran word timings become verses and words', () {
      final timings = RecitationTimings.fromMp3QuranJson(<String, Object?>{
        'data': <String, Object?>{
          'surah': 1,
          'words': <Object?>[
            <Object?>[1, 1, 100, 400, 1],
            <Object?>[1, 2, 400, 900, 1],
            <Object?>[2, 1, 1200, 1800, 1],
          ],
        },
      }, audioUrl: 'https://example.test/001.mp3')!;
      expect(timings.audioUrl, 'https://example.test/001.mp3');
      expect(timings.verses, hasLength(2));
      expect(timings.verses.first.location, '1:1');
      expect(timings.verses.first.words, hasLength(2));
      expect(timings.verses.first.words.first.word, 0);
      expect(
        timings.verseAt(const Duration(milliseconds: 500))?.location,
        '1:1',
      );
      expect(
        RecitationSource.timingsUri(reciter: 1001, chapter: 2).toString(),
        contains('/v4/recitations/206/surahs/2/word-timings'),
      );
      final luhaidan = reciterById(1003);
      expect(luhaidan.source, ReciterSource.mp3quran);
      expect(
        luhaidan.audioUrlFor(2),
        'https://server8.mp3quran.net/lhdan/002.mp3',
      );
    });
  });

  group('the reciters', () {
    test('are many, each with its own id and a name', () {
      // The list is the source's own catalogue, verified per reciter: fifteen
      // that carry word windows and twenty-two that carry the ayah's window.
      expect(kReciters.length, greaterThan(30));
      expect(
        kReciters.map((reciter) => reciter.id).toSet(),
        hasLength(kReciters.length),
      );
      for (final reciter in kReciters) {
        expect(reciter.name.trim(), isNotEmpty);
        expect(
          reciter.photoUrl?.trim() ?? '',
          isNotEmpty,
          reason: '${reciter.name} needs a portrait',
        );
      }
    });

    test('say which ones carry word timings, and the two lists agree', () {
      expect(kWordReciters, isNotEmpty);
      expect(kAyahReciters, isNotEmpty);
      for (final reciter in kWordReciters) {
        expect(reciter.wordTimings, isTrue, reason: reciter.label);
      }
      for (final reciter in kAyahReciters) {
        expect(reciter.wordTimings, isFalse, reason: reciter.label);
      }
      // The whole list is the two lists, word-by-word first.
      expect(kReciters.take(kWordReciters.length), kWordReciters);
      expect(kReciters.length, kWordReciters.length + kAyahReciters.length);
      // The ayah-only reciters are the ones the app takes the fallback for.
      expect(
        kReciters.where((reciter) => !reciter.wordTimings),
        hasLength(kAyahReciters.length),
      );
    });

    test('are searched by name, however it is spelled', () {
      expect(searchReciters(''), kReciters);
      // Alef and hamza are the same letter to a member typing fast, and a
      // trailing ha is a ta marbuta.
      expect(searchReciters('مشاري').map((reciter) => reciter.id), contains(7));
      expect(
        searchReciters('العفاسي').map((reciter) => reciter.id),
        contains(7),
      );
      expect(
        searchReciters('الحصري').map((reciter) => reciter.id),
        containsAll(<int>[6, 12]),
      );
      expect(searchReciters('لا أحد'), isEmpty);
      expect(
        searchReciters('إسلام صبحي').map((reciter) => reciter.id),
        contains(1001),
      );
      expect(
        searchReciters('السالمي').map((reciter) => reciter.id),
        contains(1002),
      );
      for (final (name, id) in <(String, int)>[
        ('المحيسني', 1005),
        ('الكردي', 1006),
        ('التركي', 1007),
        ('الثبيتي', 1008),
        ('عمير شميم', 1009),
      ]) {
        expect(
          searchReciters(name).map((reciter) => reciter.id),
          contains(id),
          reason: name,
        );
      }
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

  group('new MP3Quran and Midad reciters', () {
    test('the four full MP3Quran reciters resolve timings and audio', () {
      for (final (id, sourceId, base) in <(int, int, String)>[
        (1005, 103, 'https://server11.mp3quran.net/mhsny/'),
        (1006, 184, 'https://server6.mp3quran.net/kurdi/'),
        (
          1007,
          207,
          'https://server10.mp3quran.net/bader/Rewayat-Hafs-A-n-Assem/',
        ),
        (1008, 47, 'https://server6.mp3quran.net/thubti/'),
      ]) {
        final reciter = reciterById(id);
        expect(reciter.source, ReciterSource.mp3quran);
        expect(reciter.wordTimings, isTrue);
        expect(reciter.chapters, hasLength(114));
        expect(reciter.audioUrlFor(2), '${base}002.mp3');
        expect(
          RecitationSource.timingsUri(reciter: id, chapter: 2).toString(),
          'https://api.mp3quran.net/v4/recitations/'
          '$sourceId/surahs/2/word-timings',
        );
      }
    });

    test('Umair Shamim is present with the Midad full-surah collection', () {
      final umair = reciterById(1009);
      expect(umair.name, 'عمير شميم');
      expect(umair.source, ReciterSource.midad);
      expect(umair.audioOnly, isTrue);
      expect(umair.wordTimings, isFalse);
      expect(umair.sourceReciterId, 461256);
      expect(umair.chapters, hasLength(19));
      expect(umair.chapters, containsAll(<int>[1, 2, 36, 55, 56, 67, 112]));
      expect(umair.chapterRelative(112, 1), isNull);
      expect(umair.chapterRelative(109, 1), 112);
      expect(
        searchReciters('عمير شميم').map((reciter) => reciter.id),
        contains(1009),
      );
    });

    test('Midad page JSON resolves full-surah signed URLs only', () async {
      final page = _midadPage(<(String, String)>[
        ('001', 'https://cdn.test/001.mp3?sig=one'),
        ('036', 'https://cdn.test/036.mp3?sig=two'),
        ('116', 'https://cdn.test/116.mp3?sig=excerpt'),
      ]);
      final client = MockClient((request) async {
        expect(request.url.toString(), 'https://midad.com/collection/461256');
        return http.Response(page, 200);
      });
      final urls = await MidadSource.resolveUrls(
        461256,
        client: client,
        now: () => DateTime(2026, 12, 27),
      );
      expect(urls.keys, unorderedEquals(<int>[1, 36]));
      expect(urls[1], 'https://cdn.test/001.mp3?sig=one');
    });

    test('the store returns audio-only timings for Midad', () async {
      final page = _midadPage(<(String, String)>[
        ('001', 'https://cdn.test/001.mp3?sig=one'),
      ]);
      final store = RecitationStore(
        client: MockClient((request) async => http.Response(page, 200)),
      );
      final timings = await store.timings(reciter: 1009, chapter: 1);
      expect(timings.audioOnly, isTrue);
      expect(timings.verses, isEmpty);
      expect(timings.audioUrl, 'https://cdn.test/001.mp3?sig=one');
      await expectLater(
        store.timings(reciter: 1009, chapter: 2),
        throwsA(
          isA<RecitationUnavailable>().having(
            (error) => error.reason,
            'reason',
            'no-audio',
          ),
        ),
      );
    });

    test('the audio store lists the Midad full surahs for download', () async {
      final directory = Directory.systemTemp.createTempSync('khatwa_midad');
      addTearDown(() {
        if (directory.existsSync()) directory.deleteSync(recursive: true);
      });
      final page = _midadPage(<(String, String)>[
        ('001', 'https://cdn.test/001.mp3?sig=one'),
        ('036', 'https://cdn.test/036.mp3?sig=two'),
      ]);
      final store = RecitationAudioStore(
        client: MockClient((request) async => http.Response(page, 200)),
        root: directory,
      );
      final catalog = await store.catalog(1009);
      expect(catalog.map((chapter) => chapter.chapter), <int>[1, 36]);
      expect(catalog.first.url, 'https://cdn.test/001.mp3?sig=one');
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
