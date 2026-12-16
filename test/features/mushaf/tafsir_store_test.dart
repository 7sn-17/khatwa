import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';
import 'package:khatwa/features/mushaf/data/tafsir_store.dart';

/// A bundle carrying the two books' registry and a surah or two.
class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.assets);

  final Map<String, String> assets;

  @override
  Future<ByteData> load(String key) async {
    final body = assets[key];
    if (body == null) throw StateError('missing asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(body)));
  }
}

/// The registry, in the shape `tool/build_tafsir_pack.mjs` writes.
final String _manifest = jsonEncode(<String, Object?>{
  'version': 1,
  'attribution': 'QuranEnc.com',
  'sources': <Map<String, Object?>>[
    <String, Object?>{
      'id': 'moyassar',
      'name': 'التفسير الميسر',
      'nameEn': 'Al-Muyassar',
      'publisher': 'مجمع الملك فهد',
      'publisherEn': 'King Fahd Complex',
      'edition': 'إصدار ١.٠.٠',
      'editionEn': 'Version 1.0.0',
      'ayahCount': 6236,
      'default': true,
    },
    <String, Object?>{
      'id': 'mukhtasar',
      'name': 'المختصر في التفسير',
      'nameEn': 'Al-Mukhtasar',
      'publisher': 'مركز تفسير',
      'publisherEn': 'Tafsir Center',
      'edition': 'نسخة 2026-12-16',
      'editionEn': 'Snapshot 2026-12-16',
      'ayahCount': 6236,
    },
  ],
});

void main() {
  late TafsirStore store;

  setUp(() {
    store = TafsirStore(
      bundle: _FakeBundle(<String, String>{
        'assets/tafsir/manifest.json': _manifest,
        'assets/tafsir/moyassar/002.json': jsonEncode(<String, Object?>{
          'ayah': <String, Object?>{'1': '﴿الٓمٓ﴾ حروف', '255': 'آية الكرسي'},
        }),
        'assets/tafsir/mukhtasar/002.json': jsonEncode(<String, Object?>{
          'ayah': <String, Object?>{'1': 'باسم الله أبدأ'},
          'notes': <String, Object?>{'1': 'حاشية الناشر'},
        }),
      }),
    );
  });

  test('the registry names both books and their default', () async {
    final manifest = await store.manifest();
    expect(manifest.attribution, 'QuranEnc.com');
    expect(manifest.sources, hasLength(2));
    expect(manifest.defaultSource?.id, 'moyassar');
    expect(manifest.byId('mukhtasar')?.id, 'mukhtasar');
    expect(manifest.byId('nowhere'), isNull);
    expect(manifest.byId('moyassar')?.isDefault, isTrue);
    expect(manifest.byId('mukhtasar')?.isDefault, isFalse);
  });

  test("a source answers for the interface's language", () async {
    final manifest = await store.manifest();
    final source = manifest.byId('mukhtasar')!;
    expect(source.nameFor(arabic: true), 'المختصر في التفسير');
    expect(source.nameFor(arabic: false), 'Al-Mukhtasar');
    expect(source.publisherFor(arabic: true), 'مركز تفسير');
    expect(source.publisherFor(arabic: false), 'Tafsir Center');
    expect(source.editionFor(arabic: true), 'نسخة 2026-12-16');
    expect(source.editionFor(arabic: false), 'Snapshot 2026-12-16');
  });

  test('a name with no translation falls back to the Arabic', () {
    const source = TafsirSource(
      id: 'x',
      name: 'كتاب',
      nameEn: '',
      publisher: 'ناشر',
      publisherEn: '',
      edition: 'إصدار ١',
      editionEn: '',
      ayahCount: 0,
      isDefault: false,
    );
    expect(source.nameFor(arabic: false), 'كتاب');
    expect(source.publisherFor(arabic: false), 'ناشر');
    expect(source.editionFor(arabic: false), 'إصدار ١');
  });

  test('the tafsir of an ayah is read from its own book', () async {
    expect(await store.ayah('moyassar', 2, 1), '﴿الٓمٓ﴾ حروف');
    expect(await store.ayah('moyassar', 2, 255), 'آية الكرسي');
    expect(await store.ayah('mukhtasar', 2, 1), 'باسم الله أبدأ');
  });

  test('a book that is silent on an ayah answers null, not an error', () async {
    expect(await store.ayah('mukhtasar', 2, 255), isNull);
  });

  test("the publisher's footnotes are kept and served", () async {
    expect(await store.note('mukhtasar', 2, 1), 'حاشية الناشر');
    expect(await store.note('mukhtasar', 2, 255), isNull);
    expect(await store.note('moyassar', 2, 1), isNull);
  });

  test('a surah is parsed once and kept', () async {
    final first = await store.surahOf('moyassar', 2);
    final second = await store.surahOf('moyassar', 2);
    expect(identical(first, second), isTrue);
    // The other book is its own file, never the first book's answer.
    expect((await store.surahOf('mukhtasar', 2)).ayah(1), 'باسم الله أبدأ');
  });

  test('a surah outside the Quran is refused', () {
    expect(() => store.surahOf('moyassar', 0), throwsArgumentError);
    expect(() => store.surahOf('moyassar', 115), throwsArgumentError);
  });

  test('an unregistered book is a missing file, not a silent lie', () async {
    await expectLater(store.surahOf('nowhere', 2), throwsA(isA<StateError>()));
  });

  test('a file with no ayah map parses to an empty surah', () {
    final parsed = TafsirSurah.fromJson(const <String, Object?>{});
    expect(parsed.ayahs, isEmpty);
    expect(parsed.notes, isEmpty);
    expect(parsed.ayah(1), isNull);
  });
}
