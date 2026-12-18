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
    List<AdhkarItem> read(String file) {
      final text = raw[file];
      if (text == null) throw StateError('missing content: $file');
      final doc = jsonDecode(text) as Map<String, dynamic>;
      return (doc['items'] as List<dynamic>)
          .map((e) => _JsonItem.from(e as Map<String, dynamic>).toItem())
          .toList();
    }

    final morningEvening = read('morning_evening.json');
    return AdhkarContent._(<String, List<AdhkarItem>>{
      'morning': morningEvening,
      'evening': morningEvening,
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
  });

  factory _JsonItem.from(Map<String, dynamic> json) => _JsonItem(
    id: json['id'] as String,
    text: json['text'] as String,
    type: (json['type'] as String?) ?? 'dhikr',
    repeat: (json['repeat'] as num?)?.toInt(),
    reference: json['reference'] as String?,
    grading: json['grading'] as String?,
    verified: (json['verified'] as bool?) ?? false,
  );

  final String id;
  final String text;
  final String type;
  final int? repeat;
  final String? reference;
  final String? grading;
  final bool verified;

  AdhkarItem toItem() => AdhkarItem(
    id: id,
    text: text,
    // A missing repeat floors at one; stated counts are extracted into the
    // record by the content cleanup.
    repeat: repeat ?? 1,
    reference: reference,
    grading: grading,
    verified: verified,
  );
}
