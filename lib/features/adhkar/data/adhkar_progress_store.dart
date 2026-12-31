import 'dart:convert';

import 'package:khatwa/core/time/damascus_time.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// One category's saved progress for one local day.
class AdhkarCategoryProgress {
  /// Creates a saved progress snapshot.
  const AdhkarCategoryProgress({
    required this.counts,
    required this.completedCount,
    required this.totalCount,
  });

  /// No saved progress yet today.
  static const AdhkarCategoryProgress empty = AdhkarCategoryProgress(
    counts: <String, int>{},
    completedCount: 0,
    totalCount: 0,
  );

  /// The per-dhikr tap count, keyed by the dhikr id.
  final Map<String, int> counts;

  /// How many adhkar in the category reached their required repeat.
  final int completedCount;

  /// How many adhkar the category contains.
  final int totalCount;

  /// Whether the whole category is done today.
  bool get isCompleted => totalCount > 0 && completedCount >= totalCount;
}

/// Local, date-keyed Adhkar progress over the app's SharedPreferences.
///
/// One key per local day stores every category's progress; a save prunes old
/// days so the store stays bounded. Nothing leaves the device.
class AdhkarProgressStore {
  /// Creates a store over the app's preferences.
  AdhkarProgressStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _prefix = 'khatwa.adhkar.progress.v1';
  static const String _fontKey = 'khatwa.adhkar.font.v1';
  static const int maxDays = 14;

  /// The Damascus day key (`yyyy-MM-dd`), the same day boundary the server
  /// uses for day-based facts.
  static String dayKey(DateTime date) => DamascusTime.dayKey(date);

  /// The local anchor-day key (`yyyy-MM-dd`) for a window's start date.
  ///
  /// Window anchors are wall-clock dates in the prayer location; taking the
  /// calendar fields directly avoids a second timezone conversion shifting the
  /// key at midnight.
  static String anchorKey(DateTime day) =>
      '${day.year.toString().padLeft(4, '0')}-'
      '${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  String _keyForAnchor(DateTime day) => '$_prefix.${anchorKey(day)}';

  /// Loads [category]'s progress for [day], or [AdhkarCategoryProgress.empty].
  AdhkarCategoryProgress load(DateTime day, String category) {
    final raw = _prefs.getString(_keyForAnchor(day));
    if (raw == null) return AdhkarCategoryProgress.empty;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return AdhkarCategoryProgress.empty;
      }
      final entry = decoded[category];
      if (entry is! Map<String, dynamic>) {
        return AdhkarCategoryProgress.empty;
      }
      final counts = <String, int>{};
      final rawCounts = entry['counts'];
      if (rawCounts is Map<String, dynamic>) {
        rawCounts.forEach((id, value) {
          if (value is num) {
            final count = value.toInt();
            if (count > 0) counts[id] = count;
          }
        });
      }
      final completed = entry['completed'];
      final total = entry['total'];
      return AdhkarCategoryProgress(
        counts: counts,
        completedCount: completed is num ? completed.toInt() : 0,
        totalCount: total is num ? total.toInt() : 0,
      );
    } on Object {
      return AdhkarCategoryProgress.empty;
    }
  }

  /// Saves [counts] for [category] on [day] and records the real totals.
  Future<void> save({
    required DateTime day,
    required String category,
    required Map<String, int> counts,
    required int completedCount,
    required int totalCount,
  }) async {
    final key = _keyForAnchor(day);
    var doc = <String, dynamic>{};
    final raw = _prefs.getString(key);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) doc = decoded;
      } on Object {
        doc = <String, dynamic>{};
      }
    }
    final clean = <String, int>{
      for (final entry in counts.entries)
        if (entry.value > 0) entry.key: entry.value,
    };
    doc[category] = <String, dynamic>{
      'counts': clean,
      'completed': completedCount,
      'total': totalCount,
    };
    await _prefs.setString(key, jsonEncode(doc));
    await _prune();
  }

  /// The saved adhkar text font family, or null when none was chosen yet.
  String? loadFontFamily() => _prefs.getString(_fontKey);

  /// Saves the adhkar text font family.
  Future<void> saveFontFamily(String family) =>
      _prefs.setString(_fontKey, family);

  Future<void> _prune() async {
    final keys =
        _prefs.getKeys().where((key) => key.startsWith('$_prefix.')).toList()
          ..sort();
    if (keys.length <= maxDays) return;
    for (final key in keys.take(keys.length - maxDays)) {
      await _prefs.remove(key);
    }
  }
}
