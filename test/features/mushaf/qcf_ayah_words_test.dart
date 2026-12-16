import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/data/qcf_data.dart';

/// A bundle carrying exactly the pages a test names, and an empty page for any
/// other — the ayah lookup reads the pages around the one it is given, and a
/// test's mushaf is only two pages long.
class _FakeBundle extends CachingAssetBundle {
  _FakeBundle(this.pages);

  final Map<String, String> pages;

  @override
  Future<ByteData> load(String key) async {
    final body =
        pages[key] ??
        (key.startsWith('assets/qcf/pages/') ? '{"page":0,"lines":[]}' : null);
    if (body == null) throw StateError('missing asset: $key');
    return ByteData.sublistView(Uint8List.fromList(utf8.encode(body)));
  }
}

String _word(String location, String glyphs, String text, {bool end = false}) {
  final tail = end ? ',"e":1' : '';
  return '{"l":"$location","g":"$glyphs","t":"$text"$tail}';
}

String _page(int number, List<String> words) =>
    '{"page":$number,"lines":[{"n":1,"type":"text","words":['
    '${words.join(',')}]}]}';

void main() {
  late QcfData data;

  setUp(() {
    data = QcfData(
      bundle: _FakeBundle(<String, String>{
        // An ayah the printed mushaf splits across two pages, with its
        // verse-end medallion on the second one.
        'assets/qcf/pages/page-001.json': _page(1, <String>[
          _word('1:7', 'a', 'صِرَٰطَ'),
          _word('1:7', 'b', 'ٱلَّذِينَ'),
          _word('1:6', 'z', 'أَنْعَمْتَ'), // the ayah before it, same page
        ]),
        'assets/qcf/pages/page-002.json': _page(2, <String>[
          _word('1:7', 'c', 'أَنْعَمْتَ'),
          _word('1:7', 'd', 'عَلَيْهِمْ', end: true),
          _word('1:8', 'e', 'غَيْرِ'),
        ]),
      }),
      cacheSize: 4,
    );
  });

  test('an ayah is gathered whole, across the pages that print it', () async {
    final words = await data.ayahWords('1:7', nearPage: 1);
    expect(words, hasLength(4));
    expect(words.map((word) => word.glyphs).toList(), <String>[
      'a',
      'b',
      'c',
      'd',
    ]);
    expect(words.map((word) => word.text).toList(), <String>[
      'صِرَٰطَ',
      'ٱلَّذِينَ',
      'أَنْعَمْتَ',
      'عَلَيْهِمْ',
    ]);
    expect(words.map((word) => word.page).toList(), <int>[1, 1, 2, 2]);
  });

  test('the verse-end medallion is never part of the ayah text', () async {
    final words = await data.ayahWords('1:7', nearPage: 2);
    expect(words.map((word) => word.glyphs), isNot(contains('d')));
    expect(words, hasLength(4));
  });

  test('another ayah on the same pages is never mixed in', () async {
    final words = await data.ayahWords('1:6', nearPage: 1);
    expect(words, hasLength(1));
    expect(words.single.text, 'أَنْعَمْتَ');
    expect(words.single.page, 1);
  });

  test('a location the pages do not carry answers empty', () async {
    expect(await data.ayahWords('2:255', nearPage: 1), isEmpty);
  });

  test('the search window is clamped at the edges of the mushaf', () async {
    // Page 1 has no page before it: the window must not ask for page 0.
    expect(await data.ayahWords('1:7', nearPage: 1), hasLength(4));
  });
}
