import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';
import 'package:khatwa/features/mushaf/data/qcf_text_index.dart';

/// A bundle that carries the two test pages and answers every other page with
/// an empty one, so the index's sweep over all 604 pages can run in a test.
class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.pages);

  final Map<String, String> pages;

  @override
  Future<ByteData> load(String key) async {
    final body =
        pages[key] ??
        (key.startsWith('assets/qcf/pages/') ? '{"page":0,"lines":[]}' : null);
    if (body == null) throw FlutterError('missing asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(body)));
  }
}

String _word(String location, String glyphs, String text) =>
    '{"l":"$location","g":"$glyphs","t":"$text"}';

String _page(int number, List<String> words) =>
    '{"page":$number,"lines":[{"n":1,"type":"text","words":['
    '${words.join(',')}]}]}';

void main() {
  late QcfTextIndex index;

  setUp(() {
    final bundle = _FakeBundle(<String, String>{
      'assets/qcf/pages/page-001.json': _page(1, <String>[
        _word('1:1', 'a', 'بِسْمِ'),
        _word('1:1', 'b', 'ٱللَّهِ'),
        _word('1:1', 'c', 'ٱلرَّحْمَٰنِ'),
      ]),
      // The same ayah continues on the next printed page: the index must join
      // the two halves, never answer with a fragment.
      'assets/qcf/pages/page-002.json': _page(2, <String>[
        _word('1:1', 'd', 'ٱلرَّحِيمِ'),
        _word('1:2', 'e', 'ٱلْحَمْدُ'),
        _word('1:2', 'f', 'لِلَّهِ'),
      ]),
    });
    index = QcfTextIndex(QcfData(bundle: bundle, cacheSize: 4));
  });

  test('the index joins an ayah whose words are split across pages', () async {
    final ayahs = await index.ensure();
    expect(ayahs, hasLength(2));
    expect(ayahs.first.location, '1:1');
    expect(ayahs.first.text, 'بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ');
    expect(ayahs.first.page, 1);
    expect(ayahs.last.location, '1:2');
    expect(ayahs.last.page, 2);
  });

  test('a search ignores the diacritics the page carries', () async {
    final hits = await index.search('الحمد');
    expect(hits.map((ayah) => ayah.location), <String>['1:2']);
    final byHamza = await index.search('الرحمن');
    expect(byHamza.single.location, '1:1');
    // A bare alef finds the wasla and the dagger alif alike.
    expect((await index.search('بسم')).single.location, '1:1');
  });

  test('a lone letter is never searched', () async {
    expect(await index.search('ا'), isEmpty);
    expect(await index.search(' '), isEmpty);
  });

  test('an unmatched query finds nothing rather than everything', () async {
    expect(await index.search('الفاتحة'), isEmpty);
  });

  test('the same index is built once', () async {
    final first = await index.ensure();
    final second = await index.ensure();
    expect(identical(first, second), isTrue);
  });
}
