import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/adhkar_preview/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

/// Checks the **real bundled assets**, not a fixture: every category opens
/// content, every text is Arabic, ids are unique, and a stated count lives on
/// the item (for the repetition button) rather than inside the text.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the bundled assets hold every item with Arabic text', () async {
    final content = await AdhkarContent.load();
    final ids = <String>{};
    for (final id in AdhkarCategoryId.values) {
      final items = content.forCategory(id);
      expect(items, isNotEmpty, reason: id.name);
      for (final item in items) {
        expect(item.text.trim(), isNotEmpty);
        expect(
          RegExp(r'[\u0600-\u06FF]').hasMatch(item.text),
          isTrue,
          reason: item.id,
        );
        expect(item.repeat, greaterThanOrEqualTo(1), reason: item.id);
        ids.add(item.id);
      }
    }
    expect(ids.length, 267);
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
