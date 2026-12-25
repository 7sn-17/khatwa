import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

/// Guards the bundled Adhkar corpus against lost items, stale counts and
/// malformed records. The five Athkari groups follow Athkari 4.0.10's
/// Hisn al-Muslim selection exactly (order, prefix, count, reference, note);
/// the supplications keep the original 105 Khatwa ids, each in one door.
void main() {
  final root = Directory.current;
  final folder = Directory('${root.path}/assets/adhkar_content');

  Map<String, List<Map<String, Object?>>> load() {
    final result = <String, List<Map<String, Object?>>>{};
    for (final file in _files) {
      final decoded = jsonDecode(
        File('${folder.path}/$file').readAsStringSync(),
      ) as Map<String, Object?>;
      result[file] = (decoded['items']! as List<dynamic>)
          .cast<Map<String, Object?>>();
    }
    return result;
  }

  test('the six groups hold the exact expected counts', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);

    expect(files['morning_evening.json'], hasLength(59));
    expect(files['sleep.json'], hasLength(15));
    expect(files['prayer.json'], hasLength(13));
    expect(files['waking.json'], hasLength(3));
    expect(files['duas.json'], hasLength(105));
    expect(files['daily.json'], hasLength(216));

    expect(content.forCategory(AdhkarCategoryId.morning), hasLength(29));
    expect(content.forCategory(AdhkarCategoryId.evening), hasLength(30));
    expect(content.forCategory(AdhkarCategoryId.sleep), hasLength(15));
    expect(content.forCategory(AdhkarCategoryId.afterPrayer), hasLength(13));
    expect(content.forCategory(AdhkarCategoryId.misc), hasLength(3));
    expect(content.forCategory(AdhkarCategoryId.duas), hasLength(105));
  });

  test('every item is well-formed, Arabic and has a usable repeat', () {
    final files = load();
    final arabic = RegExp(r'[\u0600-\u06FF]');
    final corrupted = RegExp(r'[\uFB50-\uFDFF\uFE70-\uFEFF]');

    for (final entry in files.entries) {
      final seen = <String>{};
      for (final item in entry.value) {
        final id = item['id']! as String;
        final text = item['text']! as String;
        final repeat = item['repeat'];
        final reason = '${entry.key}:$id';

        expect(seen.add(id), isTrue, reason: 'duplicate id $reason');
        expect(text.trim(), isNotEmpty, reason: reason);
        expect(arabic.hasMatch(text), isTrue, reason: reason);
        expect(corrupted.hasMatch(text), isFalse, reason: reason);
        expect(repeat, isA<int>(), reason: reason);
        expect(repeat! as int, greaterThanOrEqualTo(1), reason: reason);

        expect(
          item.keys,
          containsAll(<String>[
            'id',
            'text',
            'repeat',
            'type',
            'reference',
            'grading',
            'verified',
          ]),
          reason: reason,
        );
        for (final optional in <String>[
          'prefix',
          'note',
          'reference',
          'sourceNote',
          'category',
          'eveningText',
        ]) {
          if (item.containsKey(optional) && item[optional] != null) {
            expect(item[optional], isA<String>(), reason: '$reason $optional');
          }
        }
        if (item.containsKey('periods')) {
          expect(item['periods'], isA<List<dynamic>>(), reason: reason);
        }
      }
    }
  });

  test('morning and evening carry their own Athkari selection and order', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);
    final morning = content.forCategory(AdhkarCategoryId.morning);
    final evening = content.forCategory(AdhkarCategoryId.evening);

    expect(morning, hasLength(29));
    expect(evening, hasLength(30));
    expect(morning.map((item) => item.id).toSet().length, 29);
    expect(evening.map((item) => item.id).toSet().length, 30);

    final first = morning.first;
    expect(first.id, 'athkari-m-00');
    expect(first.prefix, 'أَعُوذُ بِاللهِ مِنْ الشَّيْطَانِ الرَّجِيمِ');
    expect(first.repeat, 1);
    expect(first.reference, 'آية الكرسى - البقرة 255');
    expect(first.note, contains('من قالها حين يصبح'));
    expect(first.text, startsWith('اللّهُ لاَ إِلَـهَ'));

    final baqarah = evening.firstWhere(
      (item) => item.reference == 'البقرة 285 - 286',
    );
    expect(baqarah.id, 'athkari-e-30');
    expect(baqarah.prefix, 'أَعُوذُ بِاللهِ مِنْ الشَّيْطَانِ الرَّجِيمِ');
    expect(baqarah.note, contains('من قرأ آيتين'));
    expect(baqarah.text, contains('آمَنَ الرَّسُولُ'));

    final morningEvening = files['morning_evening.json']!;
    expect(
      morningEvening.every((item) {
        final periods = (item['periods']! as List<dynamic>).cast<String>();
        return periods.length == 1 &&
            (periods.single == 'morning' || periods.single == 'evening');
      }),
      isTrue,
    );
    expect(
      morningEvening.where((item) => item['eveningText'] != null),
      isEmpty,
    );
  });

  test('sleep, prayer and waking preserve the Athkari counts and prefixes', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);

    final sleep = content.forCategory(AdhkarCategoryId.sleep);
    expect(sleep, hasLength(15));
    expect(
      sleep.where((item) => item.id == 'athkari-sleep-98').single.repeat,
      33,
    );
    expect(
      sleep.where((item) => item.id == 'athkari-sleep-99').single.repeat,
      33,
    );
    expect(
      sleep.where((item) => item.id == 'athkari-sleep-100').single.repeat,
      34,
    );
    final baqarahSleep = sleep
        .where((item) => item.id == 'athkari-sleep-102')
        .single;
    expect(baqarahSleep.prefix, 'أَعُوذُ بِاللهِ مِنْ الشَّيْطَانِ الرَّجِيمِ');
    expect(baqarahSleep.reference, 'البقرة 285 - 286');
    expect(
      sleep.where((item) => item.id == 'athkari-sleep-104').single.prefix,
      'أذكار من قلق في فراشه ولم ينم',
    );

    final prayer = content.forCategory(AdhkarCategoryId.afterPrayer);
    expect(prayer, hasLength(13));
    expect(
      prayer.where((item) => item.id == 'athkari-prayer-72').single.repeat,
      33,
    );
    expect(
      prayer.where((item) => item.id == 'athkari-prayer-80').single.repeat,
      7,
    );
    final fajr = prayer.where((item) => item.id == 'athkari-prayer-79').single;
    expect(fajr.note, contains('بَعْد السّلامِ'));
    expect(
      prayer.where((item) => item.id == 'athkari-prayer-74').single.prefix,
      'بِسْمِ اللهِ الرَّحْمنِ الرَّحِيم',
    );

    final waking = content.forCategory(AdhkarCategoryId.misc);
    expect(waking, hasLength(3));
    expect(waking.first.id, 'athkari-waking-109');
    expect(waking.first.text, contains('الحَمْـدُ لِلّهِ'));
  });

  test('every existing dua lands in exactly one non-empty category', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);
    final duas = content.forCategory(AdhkarCategoryId.duas);
    expect(duas, hasLength(105));

    const expected = <String, int>{
      'distress': 4,
      'provision': 8,
      'healing': 3,
      'study': 5,
      'forgiveness': 11,
      'prayer': 24,
      'sleep': 5,
      'daily': 6,
      'protection': 8,
      'nature': 8,
      'afterlife': 14,
      'general': 4,
      'morning_evening': 5,
    };
    expect(expected.values.fold<int>(0, (a, b) => a + b), 105);
    expect(
      DuaCategoryId.values.map((id) => id.name).toSet(),
      expected.keys.toSet(),
    );
    for (final entry in expected.entries) {
      expect(
        content.forDuaCategory(entry.key),
        hasLength(entry.value),
        reason: entry.key,
      );
    }
    expect(duas.every((item) => item.category != null), isTrue);
    expect(
      duas.map((item) => item.id).toSet(),
      hasLength(105),
      reason: 'every supplication keeps a unique original id',
    );
    expect(
      duas.firstWhere((item) => item.id == 'hisn-073').note,
      contains('بعد السلام'),
      reason: 'sourceNote is exposed as the card note',
    );
  });
}

const List<String> _files = <String>[
  'morning_evening.json',
  'waking.json',
  'sleep.json',
  'prayer.json',
  'duas.json',
  'daily.json',
];
