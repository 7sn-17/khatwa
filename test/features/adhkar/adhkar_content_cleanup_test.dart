import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/adhkar/data/adhkar_content.dart';
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart';

/// Guards the bundled Adhkar corpus against the raw-import defects that were
/// cleaned up: editorial numbering, quote markers, repetition text, broken
/// tokens, dropped items and stale category counts.
///
/// This test reads the committed JSON from the repository root with dart:io,
/// so it never touches the network or the asset bundle.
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

  test('no item has empty text, broken markup or a non-positive repeat', () {
    final files = load();
    final forbiddenMarkup = RegExp(r'[()\[\]{}]');
    final leadingNumber = RegExp(r'^\s*\(\d+\)');
    final doubledParen = RegExp(r'\(\(|\)\)');
    final repeatedPunct = RegExp('[.،؛:!؟]{2}');
    final arabic = RegExp(r'[\u0600-\u06FF]');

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
        expect(leadingNumber.hasMatch(text), isFalse, reason: reason);
        expect(doubledParen.hasMatch(text), isFalse, reason: reason);
        expect(text.contains('%'), isFalse, reason: reason);
        expect(text.contains('\u0640'), isFalse, reason: reason);
        expect(forbiddenMarkup.hasMatch(text), isFalse, reason: reason);
        expect(repeatedPunct.hasMatch(text), isFalse, reason: reason);
        expect(text.endsWith('.'), isTrue, reason: reason);
        expect(repeat, isA<int>(), reason: reason);
        expect(repeat! as int, greaterThanOrEqualTo(1), reason: reason);

        // Every schema field is present; sourceNote is the only optional extra.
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
        );
        if (item.containsKey('sourceNote')) {
          expect(item['sourceNote'], isA<String>(), reason: reason);
        }
        if (item.containsKey('eveningText')) {
          expect(item['eveningText'], isA<String>(), reason: reason);
        }
        if (item.containsKey('periods')) {
          expect(item['periods'], isA<List<dynamic>>(), reason: reason);
        }
      }
    }
  });

  test('repetition counts are extracted and never left in the text', () {
    final files = load();
    final countPhrase = RegExp(
      '(?:مائه|ثلاث|ثلاثه|اربع|اربعه|خمس|خمسه|ست|سته|سبع|سبعه|'
      'ثمان|ثمانيه|تسع|تسعه|عشر|عشره|واحده)'
      '[^،.؛]{0,20}'
      '(?:مره|مرات|مرار|تسبيحه|تسبيحات|تكبيره|تكبيرات)',
    );

    for (final entry in files.entries) {
      for (final item in entry.value) {
        final id = item['id']! as String;
        final text = item['text']! as String;
        final folded = _fold(text);
        final reason = '${entry.key}:$id';
        expect(countPhrase.hasMatch(folded), isFalse, reason: reason);
        expect(folded.contains('ثلاثا'), isFalse, reason: reason);
        expect(folded.contains('عشر مرات'), isFalse, reason: reason);
        expect(folded.contains('مائه مره'), isFalse, reason: reason);
        expect(folded.contains('مائه مرات'), isFalse, reason: reason);
      }
    }

    final byId = <String, int>{
      for (final items in files.values)
        for (final item in items) item['id']! as String: item['repeat']! as int,
    };
    for (final entry in _knownCounts.entries) {
      expect(byId[entry.key], entry.value, reason: entry.key);
    }
    for (final entry in _knownCounts.entries) {
      expect(entry.value, greaterThanOrEqualTo(1), reason: entry.key);
    }
  });

  test('every original id survives, and the merged cards are split', () {
    final files = load();
    final expected = _expectedOriginalIds();
    for (final file in _files) {
      final ids = files[file]!.map((item) => item['id']! as String).toSet();
      for (final original in expected[file]!) {
        final split = RegExp('^${RegExp.escape(original)}[a-z]\$');
        expect(
          ids.contains(original) || ids.any(split.hasMatch),
          isTrue,
          reason: '$file lost $original',
        );
      }
    }

    final sleep = files['sleep.json']!;
    final elevenFour = sleep
        .where((item) => (item['id']! as String).startsWith('hisn-114'))
        .toList();
    expect(elevenFour.map((item) => item['id']).toList(), <String>[
      'hisn-114a',
      'hisn-114b',
      'hisn-114c',
      'hisn-114d',
    ]);
    expect(elevenFour.map((item) => item['repeat']).toList(), <int>[
      3,
      3,
      1,
      1,
    ]);
    expect(sleep.any((item) => item['id'] == 'hisn-114'), isFalse);

    final daily = files['daily.json']!;
    final oneThree = daily
        .where((item) => (item['id']! as String).startsWith('hisn-133'))
        .toList();
    expect(oneThree.map((item) => item['id']).toList(), <String>[
      'hisn-133a',
      'hisn-133b',
    ]);
    expect(oneThree.map((item) => item['repeat']).toList(), <int>[1, 1]);
    expect(daily.any((item) => item['id'] == 'hisn-133'), isFalse);

    final twoFourThree = daily
        .where((item) => (item['id']! as String).startsWith('hisn-243'))
        .toList();
    expect(twoFourThree.map((item) => item['id']).toList(), <String>[
      'hisn-243a',
      'hisn-243b',
    ]);
    expect(twoFourThree.map((item) => item['repeat']).toList(), <int>[3, 7]);

    final broken = sleep.firstWhere((item) => item['id'] == 'hisn-110');
    expect((broken['text']! as String).contains('الم'), isTrue);
  });

  test('no corrupted presentation-form glyphs remain in any text', () {
    final files = load();
    final corrupted = RegExp(r'[\uFB50-\uFDFF\uFE70-\uFEFF]');
    for (final entry in files.entries) {
      for (final item in entry.value) {
        final id = item['id']! as String;
        final text = item['text']! as String;
        expect(
          corrupted.hasMatch(text),
          isFalse,
          reason: '${entry.key}:$id has corrupted glyphs',
        );
      }
    }
  });

  test('the Muawwidhat carry the vocalised Basmala and clean Quran text', () {
    final files = load();
    const targets = <String, String>{
      'morning_evening.json': 'hisn-076',
      'sleep.json': 'hisn-099',
      'prayer.json': 'hisn-070',
    };
    const basmala = 'بِسْمِ اللَّهِ الرَّحْمَنِ الرَّحِيمِ';
    for (final entry in targets.entries) {
      final item = files[entry.key]!.firstWhere(
        (item) => item['id'] == entry.value,
      );
      final text = item['text']! as String;
      expect(
        RegExp(basmala).allMatches(text).length,
        3,
        reason: '${entry.key}:${entry.value} Basmala count',
      );
      expect(text.startsWith('$basmala قُلْ'), isTrue);
      expect(text, contains('قُلْ هُوَ اللَّهُ أَحَدٌ'));
      expect(text, contains('قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ'));
      expect(text, contains('قُلْ أَعُوذُ بِرَبِّ النَّاسِ'));
      expect(text, contains('مِنَ الْجِنَّةِ وَالنَّاسِ'));
      expect(text, isNot(contains('وَ النَّاسِ')));
      expect(text, isNot(contains('ﭑ')));
    }
  });

  test('category counts match the files and the landing mapping', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);

    const fileCounts = <String, int>{
      'morning_evening.json': 24,
      'waking.json': 4,
      'sleep.json': 20,
      'prayer.json': 8,
      'duas.json': 105,
      'daily.json': 216,
    };
    const categoryFiles = <AdhkarCategoryId, String>{
      AdhkarCategoryId.morning: 'morning_evening.json',
      AdhkarCategoryId.evening: 'morning_evening.json',
      AdhkarCategoryId.sleep: 'sleep.json',
      AdhkarCategoryId.afterPrayer: 'prayer.json',
      AdhkarCategoryId.misc: 'waking.json',
      AdhkarCategoryId.duas: 'duas.json',
    };

    for (final file in _files) {
      expect(files[file]!.length, fileCounts[file], reason: file);
    }
    final total = files.values.fold<int>(0, (sum, items) => sum + items.length);
    expect(total, greaterThanOrEqualTo(372));
    expect(total, 377);

    const categoryCounts = <AdhkarCategoryId, int>{
      AdhkarCategoryId.morning: 23,
      AdhkarCategoryId.evening: 21,
      AdhkarCategoryId.sleep: 20,
      AdhkarCategoryId.afterPrayer: 8,
      AdhkarCategoryId.misc: 4,
      AdhkarCategoryId.duas: 105,
    };
    for (final entry in categoryFiles.entries) {
      expect(
        content.forCategory(entry.key).length,
        categoryCounts[entry.key],
        reason: entry.key.name,
      );
    }
  });

  test('morning and evening carry their own wording and period items', () {
    final files = load();
    final raw = <String, String>{
      for (final file in _files)
        file: File('${folder.path}/$file').readAsStringSync(),
    };
    final content = AdhkarContent.fromJson(raw);
    final morning = content.forCategory(AdhkarCategoryId.morning);
    final evening = content.forCategory(AdhkarCategoryId.evening);

    expect(morning, hasLength(23));
    expect(evening, hasLength(21));
    final morningIds = morning.map((item) => item.id).toSet();
    final eveningIds = evening.map((item) => item.id).toSet();
    // Morning-only items never appear in the evening, and vice versa.
    for (final id in <String>['hisn-093', 'hisn-094', 'hisn-095']) {
      expect(morningIds, contains(id));
      expect(eveningIds, isNot(contains(id)));
    }
    expect(eveningIds, contains('hisn-097'));
    expect(morningIds, isNot(contains('hisn-097')));

    AdhkarItem itemOf(List<AdhkarItem> items, String id) =>
        items.firstWhere((item) => item.id == id);
    expect(itemOf(morning, 'hisn-077').text, startsWith('أَصْبَحْنَا'));
    expect(itemOf(evening, 'hisn-077').text, startsWith('أَمْسَيْنَا'));
    expect(itemOf(evening, 'hisn-077').text, contains('اللَّيْلَةِ'));
    expect(itemOf(morning, 'hisn-078').text, contains('النُّشُورُ'));
    expect(itemOf(evening, 'hisn-078').text, contains('الْمَصِيرُ'));
    expect(itemOf(evening, 'hisn-080').text, contains('أَمْسَيْتُ'));
    expect(itemOf(evening, 'hisn-081').text, contains('مَا أَمْسَى بِي'));
    expect(itemOf(evening, 'hisn-089').text, startsWith('أَمْسَيْنَا'));
    expect(itemOf(evening, 'hisn-090').text, startsWith('أَمْسَيْنَا'));
    expect(files['morning_evening.json'], hasLength(24));
  });
}

String _fold(String input) => input
    .replaceAll(RegExp('[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]'), '')
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ى', 'ي')
    .replaceAll('ة', 'ه');

Map<String, Set<String>> _expectedOriginalIds() {
  final result = <String, Set<String>>{};
  for (final line in _originalIds.trim().split('\n')) {
    final parts = line.trim().split(RegExp(r'\s+'));
    final file = '${parts.first}.json';
    result.putIfAbsent(file, () => <String>{}).addAll(parts.skip(1));
  }
  return result;
}

const List<String> _files = <String>[
  'morning_evening.json',
  'waking.json',
  'sleep.json',
  'prayer.json',
  'duas.json',
  'daily.json',
];

/// The original ids of all 372 bundled entries, per file. Every id must still
/// exist, or be represented by a lowercase-letter split suffix.
const String _originalIds = '''
morning_evening hisn-075 hisn-076 hisn-077 hisn-078 hisn-079 hisn-080 hisn-081
morning_evening hisn-082 hisn-083 hisn-084 hisn-085 hisn-086 hisn-087 hisn-088
morning_evening hisn-089 hisn-090 hisn-091 hisn-092 hisn-093 hisn-094 hisn-095
morning_evening hisn-096 hisn-097 hisn-098
waking hisn-001 hisn-002 hisn-003 hisn-004
sleep hisn-099 hisn-100 hisn-101 hisn-102 hisn-103 hisn-104 hisn-105 hisn-106
sleep hisn-107 hisn-108 hisn-109 hisn-110 hisn-111 hisn-112 hisn-113 hisn-114
sleep hisn-115
prayer hisn-066 hisn-067 hisn-068 hisn-069 hisn-070 hisn-071 hisn-072 hisn-073
duas hisn-078 hisn-079 hisn-080 hisn-081 hisn-082 hisn-084 hisn-085 hisn-089
duas hisn-095 hisn-098 hisn-006 hisn-010 hisn-014 hisn-015 hisn-017 hisn-019
duas hisn-020 hisn-021 hisn-025 hisn-027 hisn-028 hisn-029 hisn-030 hisn-032
duas hisn-034 hisn-036 hisn-040 hisn-042 hisn-044 hisn-046 hisn-047 hisn-049
duas hisn-051 hisn-053 hisn-054 hisn-055 hisn-056 hisn-057 hisn-058 hisn-059
duas hisn-060 hisn-061 hisn-062 hisn-063 hisn-064 hisn-065 hisn-116 hisn-117
duas hisn-118 hisn-120 hisn-121 hisn-123 hisn-126 hisn-127 hisn-129 hisn-130
duas hisn-131 hisn-132 hisn-136 hisn-137 hisn-139 hisn-150 hisn-154 hisn-155
duas hisn-156 hisn-157 hisn-158 hisn-159 hisn-160 hisn-161 hisn-164 hisn-166
duas hisn-167 hisn-169 hisn-170 hisn-171 hisn-172 hisn-174 hisn-175 hisn-177
duas hisn-179 hisn-182 hisn-183 hisn-187 hisn-191 hisn-192 hisn-196 hisn-203
duas hisn-205 hisn-208 hisn-230 hisn-232 hisn-233 hisn-246 hisn-262 hisn-263
duas hisn-103 hisn-104 hisn-105 hisn-107 hisn-109 hisn-111 hisn-066 hisn-067
duas hisn-073
daily hisn-005 hisn-006 hisn-007 hisn-008 hisn-009 hisn-010 hisn-011 hisn-012
daily hisn-013 hisn-014 hisn-015 hisn-016 hisn-017 hisn-018 hisn-019 hisn-020
daily hisn-021 hisn-022 hisn-023 hisn-024 hisn-025 hisn-026 hisn-027 hisn-028
daily hisn-029 hisn-030 hisn-031 hisn-032 hisn-033 hisn-034 hisn-035 hisn-036
daily hisn-037 hisn-038 hisn-039 hisn-040 hisn-041 hisn-042 hisn-043 hisn-044
daily hisn-045 hisn-046 hisn-047 hisn-048 hisn-049 hisn-050 hisn-051 hisn-052
daily hisn-053 hisn-054 hisn-055 hisn-056 hisn-057 hisn-058 hisn-059 hisn-060
daily hisn-061 hisn-062 hisn-063 hisn-064 hisn-065 hisn-074 hisn-116 hisn-117
daily hisn-118 hisn-119 hisn-120 hisn-121 hisn-122 hisn-123 hisn-124 hisn-125
daily hisn-126 hisn-127 hisn-128 hisn-129 hisn-130 hisn-131 hisn-132 hisn-133
daily hisn-134 hisn-135 hisn-136 hisn-137 hisn-138 hisn-139 hisn-140 hisn-141
daily hisn-142 hisn-143 hisn-144 hisn-145 hisn-146 hisn-147 hisn-148 hisn-149
daily hisn-150 hisn-151 hisn-152 hisn-153 hisn-154 hisn-155 hisn-156 hisn-157
daily hisn-158 hisn-159 hisn-160 hisn-161 hisn-162 hisn-163 hisn-164 hisn-165
daily hisn-166 hisn-167 hisn-168 hisn-169 hisn-170 hisn-171 hisn-172 hisn-173
daily hisn-174 hisn-175 hisn-176 hisn-177 hisn-178 hisn-179 hisn-180 hisn-181
daily hisn-182 hisn-183 hisn-184 hisn-185 hisn-186 hisn-187 hisn-188 hisn-189
daily hisn-190 hisn-191 hisn-192 hisn-193 hisn-194 hisn-195 hisn-196 hisn-197
daily hisn-198 hisn-199 hisn-200 hisn-201 hisn-202 hisn-203 hisn-204 hisn-205
daily hisn-206 hisn-207 hisn-208 hisn-209 hisn-210 hisn-211 hisn-212 hisn-213
daily hisn-214 hisn-215 hisn-216 hisn-217 hisn-218 hisn-219 hisn-220 hisn-221
daily hisn-222 hisn-223 hisn-224 hisn-225 hisn-226 hisn-227 hisn-228 hisn-229
daily hisn-230 hisn-231 hisn-232 hisn-233 hisn-234 hisn-235 hisn-236 hisn-237
daily hisn-238 hisn-239 hisn-240 hisn-241 hisn-242 hisn-243 hisn-244 hisn-245
daily hisn-246 hisn-247 hisn-248 hisn-249 hisn-250 hisn-251 hisn-252 hisn-253
daily hisn-254 hisn-255 hisn-256 hisn-257 hisn-258 hisn-259 hisn-260 hisn-261
daily hisn-262 hisn-263 hisn-264 hisn-265 hisn-266 hisn-267
''';

/// Counts stated by the source or already carried by the reviewed items.
const Map<String, int> _knownCounts = <String, int>{
  'hisn-031': 3,
  'hisn-033': 3,
  'hisn-041': 3,
  'hisn-066': 3,
  'hisn-067': 3,
  'hisn-069': 33,
  'hisn-072': 10,
  'hisn-076': 3,
  'hisn-080': 4,
  'hisn-082': 3,
  'hisn-083': 7,
  'hisn-086': 3,
  'hisn-087': 3,
  'hisn-091': 100,
  'hisn-092': 10,
  'hisn-093': 100,
  'hisn-094': 3,
  'hisn-096': 100,
  'hisn-097': 3,
  'hisn-098': 10,
  'hisn-099': 3,
  'hisn-106': 33,
  'hisn-114a': 3,
  'hisn-114b': 3,
  'hisn-119': 3,
  'hisn-130': 3,
  'hisn-138': 3,
  'hisn-148': 7,
  'hisn-195': 100,
  'hisn-236': 3,
  'hisn-243a': 3,
  'hisn-243b': 7,
  'hisn-248': 70,
  'hisn-249': 100,
  'hisn-253': 100,
  'hisn-254': 100,
  'hisn-255': 10,
  'hisn-258': 100,
};
