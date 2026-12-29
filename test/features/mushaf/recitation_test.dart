import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/mushaf/application/recitation_controller.dart';
import 'package:khatwa/features/mushaf/data/recitation_reciters.dart';
import 'package:khatwa/features/mushaf/data/recitation_store.dart';
import 'package:khatwa/features/mushaf/data/recitation_timings.dart';
import 'package:khatwa/features/mushaf/presentation/recitation_card.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The recitation's data: the document the source publishes, what it means, and
/// what is kept on the phone.
class _NoTimingsStore extends RecitationStore {
  @override
  Future<RecitationTimings> timings({
    required int reciter,
    required int chapter,
  }) async => throw const RecitationUnavailable('offline');
}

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

  group('the player controls', () {
    test('the transport mirrors previous/next for Arabic RTL', () {
      expect(kRecitationPreviousIcon, LucideIcons.skipForward);
      expect(kRecitationNextIcon, LucideIcons.skipBack);
    });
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

    test('a breath between words keeps the last word highlighted', () {
      const verse = VerseTiming(
        location: '1:1',
        start: Duration.zero,
        end: Duration(seconds: 3),
        words: <WordTiming>[
          WordTiming(
            word: 0,
            start: Duration.zero,
            end: Duration(milliseconds: 500),
          ),
          WordTiming(
            word: 1,
            start: Duration(milliseconds: 900),
            end: Duration(milliseconds: 1400),
          ),
        ],
      );
      expect(verse.wordAt(const Duration(milliseconds: 700)), 0);
      expect(verse.wordAt(const Duration(milliseconds: 2000)), 1);
    });

    test('the source URL asks for one surah with its segments', () {
      expect(
        RecitationSource.timingsUri(reciter: 7, chapter: 2).toString(),
        contains('/reciters/7/audio_files?chapter=2&segments=true'),
      );
    });

    test('MP3Quran ayah timings seek to the chosen ayah exactly', () {
      final timings = RecitationTimings.fromMp3QuranAyahJson(<String, Object?>{
        'data': <String, Object?>{
          'surah': 2,
          'ayahs': <Object?>[
            <Object?>[0, 73, 4214],
            <Object?>[1, 4490, 14340],
            <Object?>[2, 14450, 21510],
          ],
        },
      }, audioUrl: 'https://example.test/002.mp3')!;
      expect(timings.audioUrl, 'https://example.test/002.mp3');
      expect(timings.verses, hasLength(2));
      expect(timings.verses.first.location, '2:1');
      expect(timings.verses.first.start, const Duration(milliseconds: 4490));
      expect(timings.verses.last.end, const Duration(milliseconds: 21510));
      expect(timings.verse('2:2')?.start, const Duration(milliseconds: 14450));
      expect(
        timings.verseAt(const Duration(milliseconds: 15000))?.location,
        '2:2',
      );
    });

    test('an ayah-by-ayah reciter asks for MP3Quran ayah timings', () {
      final maher = reciterById(159);
      expect(maher.source, ReciterSource.mp3quran);
      expect(maher.wordTimings, isFalse);
      expect(maher.sourceReciterId, 125);
      expect(
        maher.audioUrlFor(2),
        'https://server12.mp3quran.net/maher/'
        'Almusshaf-Al-Mojawwad/002.mp3',
      );
      expect(
        RecitationSource.timingsUri(reciter: 159, chapter: 2).toString(),
        'https://api.mp3quran.net/v4/recitations/125/'
        'surahs/2/ayah-timings',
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

    test('every ayah reciter has a verified timing source', () {
      for (final reciter in kAyahReciters) {
        if (reciter.id == 44) {
          expect(reciter.source, ReciterSource.quranCdn, reason: reciter.label);
          continue;
        }
        expect(reciter.source, ReciterSource.mp3quran, reason: reciter.label);
        expect(reciter.sourceId, isNotNull, reason: reciter.label);
        expect(reciter.audioUrlFor(2), isNotEmpty, reason: reciter.label);
        expect(
          RecitationSource.timingsUri(
            reciter: reciter.id,
            chapter: 2,
          ).toString(),
          contains('/surahs/2/ayah-timings'),
          reason: reciter.label,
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

  group('the chosen reciter', () {
    test('persists the chosen name and uses it on the next start', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final prefs = await SharedPreferences.getInstance();
      final first = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(first.dispose);
      expect(first.read(recitationControllerProvider).reciter, isNull);

      final maher = reciterById(159);
      await first.read(recitationControllerProvider.notifier).setReciter(maher);
      expect(first.read(recitationControllerProvider).reciter?.id, 159);
      expect(prefs.getInt(RecitationController.reciterKey), 159);

      final second = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          recitationStoreProvider.overrideWithValue(_NoTimingsStore()),
        ],
      );
      addTearDown(second.dispose);
      expect(second.read(recitationControllerProvider).reciter, isNull);
      await second
          .read(recitationControllerProvider.notifier)
          .start(location: '1:1');
      expect(second.read(recitationControllerProvider).reciter?.id, 159);
    });

    test('an unknown stored id falls back to the default', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{
        RecitationController.reciterKey: 999,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          recitationStoreProvider.overrideWithValue(_NoTimingsStore()),
        ],
      );
      addTearDown(container.dispose);
      await container
          .read(recitationControllerProvider.notifier)
          .start(location: '1:1');
      expect(
        container.read(recitationControllerProvider).reciter?.id,
        kDefaultReciterId,
      );
    });
  });

  group('new MP3Quran reciters', () {
    test('the three new full MP3Quran reciters resolve timings and audio', () {
      for (final (id, sourceId, base) in <(int, int, String)>[
        (1005, 103, 'https://server11.mp3quran.net/mhsny/'),
        (1006, 184, 'https://server6.mp3quran.net/kurdi/'),
        (
          1007,
          207,
          'https://server10.mp3quran.net/bader/Rewayat-Hafs-A-n-Assem/',
        ),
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

    test('removed partial/imageless new entries are not in the catalogue', () {
      expect(reciterById(1008).id, isNot(1008));
      expect(reciterById(1009).id, isNot(1009));
      expect(searchReciters('عمير شميم'), isEmpty);
      expect(searchReciters('الثبيتي'), isEmpty);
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
