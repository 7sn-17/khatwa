import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:khatwa/features/mushaf/data/tafsir_source.dart';

/// The ayahs of one surah in one tafsir book.
class TafsirSurah {
  /// Creates a surah's worth of tafsir.
  const TafsirSurah({required this.ayahs, this.notes = const <int, String>{}});

  /// Reads one surah file.
  factory TafsirSurah.fromJson(Map<String, Object?> json) {
    final ayahs = <int, String>{};
    final rawAyahs = json['ayah'] as Map<String, Object?>? ?? const {};
    for (final entry in rawAyahs.entries) {
      final text = entry.value as String?;
      if (text == null || text.isEmpty) continue;
      ayahs[int.parse(entry.key)] = text;
    }
    final notes = <int, String>{};
    final rawNotes = json['notes'] as Map<String, Object?>? ?? const {};
    for (final entry in rawNotes.entries) {
      final text = entry.value as String?;
      if (text == null || text.isEmpty) continue;
      notes[int.parse(entry.key)] = text;
    }
    return TafsirSurah(ayahs: ayahs, notes: notes);
  }

  /// The explanation of each ayah, keyed by ayah number.
  final Map<int, String> ayahs;

  /// The publisher's own footnotes, keyed by ayah number.
  final Map<int, String> notes;

  /// The explanation of [ayah], or null when the book is silent on it.
  String? ayah(int ayah) => ayahs[ayah];

  /// The footnotes of [ayah], or null.
  String? note(int ayah) => notes[ayah];
}

/// The bundled tafsir books, read one surah at a time.
///
/// The whole corpus is ~4 MB on disk, so it is never parsed at once: a surah's
/// file is read on demand (about 20 KB) and kept in a small LRU, which makes
/// opening the tafsir of ayah after ayah in one surah cost a single read.
/// Everything here is local — the app reads the explanation of an ayah with no
/// connection at all.
class TafsirStore {
  /// Creates a store over [bundle] (which tests can replace).
  TafsirStore({AssetBundle? bundle, this.cacheSize = 6})
    : _bundle = bundle ?? rootBundle;

  /// How many parsed surah files are kept in memory.
  final int cacheSize;

  final AssetBundle _bundle;
  final LinkedHashMap<String, TafsirSurah> _cache =
      LinkedHashMap<String, TafsirSurah>();
  final Map<String, Future<TafsirSurah>> _loading =
      <String, Future<TafsirSurah>>{};

  Future<TafsirManifest>? _manifest;

  /// The registry of bundled books.
  Future<TafsirManifest> manifest() => _manifest ??= _readManifest();

  /// The explanation of `surah:ayah` in the book [sourceId], or null when that
  /// book has none.
  ///
  /// It is keyed by the **location**, never by a page: an ayah the printed
  /// mushaf splits across two pages still has its one, complete explanation.
  Future<String?> ayah(String sourceId, int surah, int ayah) async {
    final parsed = await surahOf(sourceId, surah);
    return parsed.ayah(ayah);
  }

  /// The publisher's footnotes for `surah:ayah`, or null.
  Future<String?> note(String sourceId, int surah, int ayah) async {
    final parsed = await surahOf(sourceId, surah);
    return parsed.note(ayah);
  }

  /// One surah of one book, from memory when it was read already.
  Future<TafsirSurah> surahOf(String sourceId, int surah) {
    if (surah < 1 || surah > 114) {
      throw ArgumentError.value(surah, 'surah', 'must be 1..114');
    }
    final key = '$sourceId/$surah';
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      return Future<TafsirSurah>.syncValue(cached);
    }
    final inFlight = _loading[key];
    if (inFlight != null) return inFlight;
    final future = _readSurah(sourceId, surah);
    _loading[key] = future;
    return future.whenComplete(() => _loading.remove(key));
  }

  Future<TafsirManifest> _readManifest() async {
    final raw = await _bundle.loadString('assets/tafsir/manifest.json');
    return TafsirManifest.fromJson(jsonDecode(raw) as Map<String, Object?>);
  }

  Future<TafsirSurah> _readSurah(String sourceId, int surah) async {
    final key = '$sourceId/$surah';
    final name =
        'assets/tafsir/$sourceId/${surah.toString().padLeft(3, '0')}.json';
    final raw = await _bundle.loadString(name);
    final parsed = TafsirSurah.fromJson(
      jsonDecode(raw) as Map<String, Object?>,
    );
    if (_cache.length >= cacheSize) _cache.remove(_cache.keys.first);
    _cache[key] = parsed;
    return parsed;
  }
}
