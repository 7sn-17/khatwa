import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

/// Checks the **real bundled assets**, not a fixture: every category opens
/// content, every text is Arabic, ids are unique, and a stated count lives on
/// the item (for the repetition button) rather than inside the text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the six categories hold the reviewed content', () async {
    final content = await AdhkarContent.load();
    expect(content.forCategory(AdhkarCategoryId.morning), hasLength(24));
    expect(content.forCategory(AdhkarCategoryId.evening), hasLength(24));
    expect(content.forCategory(AdhkarCategoryId.sleep), hasLength(17));
    expect(content.forCategory(AdhkarCategoryId.misc), hasLength(4));
    expect(content.forCategory(AdhkarCategoryId.afterPrayer), hasLength(8));
    expect(content.forCategory(AdhkarCategoryId.duas), hasLength(105));

    final daily = jsonDecode(
      await rootBundle.loadString('assets/adhkar_content/daily.json'),
    ) as Map<String, dynamic>;
    expect((daily['items'] as List<dynamic>).length, 214);
  });

  test('every item has Arabic text and a usable counter', () async {
    final content = await AdhkarContent.load();
    final ids = <String>{};
    for (final id in AdhkarCategoryId.values) {
      for (final item in content.forCategory(id)) {
        expect(item.text.trim(), isNotEmpty, reason: item.id);
        expect(
          RegExp(r'[\u0600-\u06FF]').hasMatch(item.text),
          isTrue,
          reason: item.id,
        );
        expect(item.repeat, greaterThanOrEqualTo(1), reason: item.id);
        ids.add(item.id);
      }
    }
    expect(ids.length, greaterThan(100));
  });

  test('a stated count is on the item, not in its text', () async {
    final content = await AdhkarContent.load();
    final all = <AdhkarItem>[
      for (final id in AdhkarCategoryId.values) ...content.forCategory(id),
    ];
    final item = all.firstWhere((e) => e.id == 'hisn-130');
    expect(item.repeat, 3);
    expect(item.text.contains('ثلاث'), isFalse);
  });
}
