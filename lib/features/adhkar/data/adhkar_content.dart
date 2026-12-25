import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:khatwa/features/azkar_lab/reading/adhkar_item.dart';
import 'package:khatwa/ui/models/adhkar_category_view.dart'
    show AdhkarCategoryId;

/// The local asset file each Adhkar category reads.
///
/// Morning and evening share one file because the source (Hisn al-Muslim)
/// keeps them in a single chapter; `misc` is the waking-up card, which reads
/// the waking adhkar. Everything is bundled: no network request loads content.
const Map<AdhkarCategoryId, String> kCategoryKey = <AdhkarCategoryId, String>{
  AdhkarCategoryId.morning: 'morning',
  AdhkarCategoryId.evening: 'evening',
  AdhkarCategoryId.sleep: 'sleep',
  AdhkarCategoryId.afterPrayer: 'after_prayer',
  AdhkarCategoryId.misc: 'waking',
  AdhkarCategoryId.duas: 'duas',
};

/// The Adhkar content, parsed from the bundled Hisn al-Muslim JSON.
///
/// The text is the source's own (from the `khatwa-adhkar` content repository);
/// nothing is invented here. `repeat` carries the count the source states
/// (defaulting to 1 when none is stated), and the display text carries only the
/// dhikr wording. An optional `sourceNote` keeps guidance or an alternative
/// count/context as metadata and is not rendered.
class AdhkarContent {
  AdhkarContent._(this._items);

  /// Parses the JSON documents in [raw] (keyed by file name).
  ///
  /// Pure, so a test can feed it small fixtures without the asset bundle.
  factory AdhkarContent.fromJson(Map<String, String> raw) {
    List<AdhkarItem> read(String file, {String? period}) {
      final text = raw[file];
      if (text == null) throw StateError('missing content: $file');
      final doc = jsonDecode(text) as Map<String, dynamic>;
      final items = <AdhkarItem>[];
      for (final entry in doc['items'] as List<dynamic>) {
        final item = _JsonItem.from(entry as Map<String, dynamic>);
        if (period != null &&
            item.periods != null &&
            !item.periods!.contains(period)) {
          continue;
        }
        final override = period == 'evening' ? item.eveningText : null;
        items.add(item.toItem(textOverride: override));
      }
      return items;
    }

    return AdhkarContent._(<String, List<AdhkarItem>>{
      'morning': read('morning_evening.json', period: 'morning'),
      'evening': read('morning_evening.json', period: 'evening'),
      'sleep': read('sleep.json'),
      'after_prayer': read('prayer.json'),
      'waking': read('waking.json'),
      'duas': read('duas.json'),
      'daily': read('daily.json'),
    });
  }

  final Map<String, List<AdhkarItem>> _items;

  /// The bundled asset files that hold Adhkar content.
  static const List<String> assetFiles = <String>[
    'morning_evening.json',
    'waking.json',
    'sleep.json',
    'prayer.json',
    'duas.json',
    'daily.json',
  ];

  /// Loads every bundled file and parses it.
  static Future<AdhkarContent> load() async {
    final raw = <String, String>{};
    for (final file in assetFiles) {
      raw[file] = await rootBundle.loadString('assets/adhkar_content/$file');
    }
    return AdhkarContent.fromJson(raw);
  }

  /// The items one category of the Adhkar screen opens.
  List<AdhkarItem> forCategory(AdhkarCategoryId id) =>
      _items[kCategoryKey[id]] ?? const <AdhkarItem>[];

  /// The supplications that belong to one Dua category, in their source order.
  List<AdhkarItem> forDuaCategory(String category) => <AdhkarItem>[
    for (final item in _items['duas'] ?? const <AdhkarItem>[])
      if (item.category == category) item,
  ];

  /// How many supplications belong to [category].
  int duaCategoryCount(String category) =>
      (_items['duas'] ?? const <AdhkarItem>[])
          .where((item) => item.category == category)
          .length;
}

class _JsonItem {
  const _JsonItem({
    required this.id,
    required this.text,
    required this.type,
    required this.repeat,
    required this.reference,
    required this.grading,
    required this.verified,
    this.prefix,
    this.note,
    this.category,
    this.eveningText,
    this.periods,
  });

  factory _JsonItem.from(Map<String, dynamic> json) => _JsonItem(
    id: json['id'] as String,
    text: json['text'] as String,
    type: (json['type'] as String?) ?? 'dhikr',
    repeat: (json['repeat'] as num?)?.toInt(),
    reference: json['reference'] as String?,
    grading: json['grading'] as String?,
    verified: (json['verified'] as bool?) ?? false,
    prefix: json['prefix'] as String?,
    note: (json['note'] ?? json['sourceNote']) as String?,
    category: json['category'] as String?,
    eveningText: json['eveningText'] as String?,
    periods: (json['periods'] as List<dynamic>?)?.cast<String>().toSet(),
  );

  final String id;
  final String text;
  final String type;
  final int? repeat;
  final String? reference;
  final String? grading;
  final bool verified;

  /// Optional opening line and note/virtue under the dhikr.
  final String? prefix;
  final String? note;

  /// Optional Dua category key for the supplications collection.
  final String? category;

  /// Optional evening wording for an item whose morning form differs.
  final String? eveningText;

  /// Optional period names this item belongs to (morning/evening); null means
  /// both.
  final Set<String>? periods;

  AdhkarItem toItem({String? textOverride}) => AdhkarItem(
    id: id,
    text: textOverride ?? text,
    // A missing repeat floors at one; stated counts are extracted into the
    // record by the content cleanup.
    repeat: repeat ?? 1,
    prefix: prefix,
    note: note,
    category: category,
    reference: reference,
    grading: grading,
    verified: verified,
  );
}
