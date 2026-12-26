import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/mushaf/presentation/tafsir_highlight.dart';

void main() {
  test(
    'highlights key emerald and gold phrases while keeping the original text',
    () {
      const text =
          'إن الذين صَدَّقوا بالله ورسوله وعملوا بشرعه والذين تركوا ديارهم، '
          'وجاهدوا في سبيل الله، أولئك يطمعون في فضل الله وثوابه. '
          'والله غفور لذنوب عباده المؤمنين، رحيم بهم رحمة واسعة.';
      final spans = highlightTafsir(text);
      expect(spans.map((s) => s.text).join(), text);
      expect(spans.any((s) => s.kind == TafsirHighlightKind.emerald), isTrue);
      expect(spans.any((s) => s.kind == TafsirHighlightKind.gold), isTrue);
      final emerald = spans
          .where((s) => s.kind == TafsirHighlightKind.emerald)
          .map((s) => s.text)
          .join(' ');
      expect(emerald, contains('صَدَّقوا بالله ورسوله'));
      expect(emerald, contains('جاهدوا في سبيل الله'));
      final gold = spans
          .where((s) => s.kind == TafsirHighlightKind.gold)
          .map((s) => s.text)
          .join(' ');
      expect(gold, contains('فضل الله وثوابه'));
    },
  );

  test('plain text with no key phrase stays one ordinary span', () {
    const text = 'كلام عادي بلا عبارات مفتاحية.';
    final spans = highlightTafsir(text);
    expect(spans, hasLength(1));
    expect(spans.single.kind, isNull);
    expect(spans.single.text, text);
  });

  test('an empty tafsir produces no spans', () {
    expect(highlightTafsir(''), isEmpty);
  });
}
