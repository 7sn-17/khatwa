// Fixtures are JSON documents concatenated without spaces on purpose.
// ignore_for_file: missing_whitespace_between_adjacent_strings
import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

const String _me =
    '{"items":['
    '{"id":"h-1","prefix":"بِسْمِ اللَّهِ","text":"سُبْحَانَ اللَّهِ",'
    '"repeat":null,"type":"dhikr","reference":"البقرة 255","grading":null,'
    '"verified":false,"note":"فضل","periods":["morning"]},'
    '{"id":"h-2","text":"اللَّهُمَّ اغْفِرْ","repeat":3,"type":"dua",'
    '"reference":null,"grading":null,"verified":false,"periods":["evening"]}]}';
const String _one =
    '{"items":[{"id":"X","text":"ذِكْرٌ","repeat":null,'
    '"type":"dhikr","reference":null,"grading":null,"verified":false}]}';
const String _duas =
    '{"items":['
    '{"id":"d-1","category":"distress","text":"دُعَاءٌ","repeat":1,'
    '"type":"dua","reference":null,"grading":null,"verified":false},'
    '{"id":"d-2","category":"provision","text":"دُعَاءٌ آخَر","repeat":1,'
    '"type":"dua","reference":null,"grading":null,"verified":false}]}';

AdhkarContent _content() => AdhkarContent.fromJson(const <String, String>{
  'morning_evening.json': _me,
  'waking.json': _one,
  'sleep.json': _one,
  'prayer.json': _one,
  'duas.json': _duas,
  'daily.json': _one,
});

void main() {
  test('morning and evening share the source chapter, split by period', () {
    final content = _content();
    expect(content.forCategory(AdhkarCategoryId.morning), hasLength(1));
    expect(content.forCategory(AdhkarCategoryId.evening), hasLength(1));
  });

  test('the six cards open their own content', () {
    final content = _content();
    expect(content.forCategory(AdhkarCategoryId.misc), hasLength(1));
    expect(content.forCategory(AdhkarCategoryId.sleep), hasLength(1));
    expect(content.forCategory(AdhkarCategoryId.afterPrayer), hasLength(1));
    expect(content.forCategory(AdhkarCategoryId.duas), hasLength(2));
  });

  test('an unknown repeat is a floor, never a claimed count', () {
    final content = _content();
    final items = content.forCategory(AdhkarCategoryId.morning);
    expect(items.first.repeat, 1);
    expect(items.first.prefix, 'بِسْمِ اللَّهِ');
    expect(items.first.reference, 'البقرة 255');
    expect(items.first.note, 'فضل');
  });

  test('every one of the six categories maps to a content key', () {
    for (final id in AdhkarCategoryId.values) {
      expect(kCategoryKey.containsKey(id), isTrue, reason: id.name);
    }
  });

  test('supplications are readable by their category door', () {
    final content = _content();
    expect(content.forDuaCategory('distress').single.id, 'd-1');
    expect(content.forDuaCategory('provision').single.id, 'd-2');
    expect(content.duaCategoryCount('distress'), 1);
    expect(content.forDuaCategory('missing'), isEmpty);
  });
}
