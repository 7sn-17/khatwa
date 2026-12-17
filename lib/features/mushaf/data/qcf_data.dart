import 'dart:collection';
import 'dart:convert';

import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:khatwa/features/mushaf/data/qcf_pack.dart';

/// The expected identity of one downloaded font chunk.
class QcfFontEntry {
  /// Creates an entry.
  const QcfFontEntry({required this.bytes, required this.sha256});

  /// The raw TTF size, in bytes.
  final int bytes;

  /// The SHA-256 of the raw TTF, hex.
  final String sha256;
}

/// One word of an ayah as it is printed: the glyphs, the plain text beside
/// them, and the page whose font makes those glyphs real.
class QcfAyahWord {
  /// Creates a word.
  const QcfAyahWord({
    required this.page,
    required this.glyphs,
    required this.text,
  });

  /// The page the word is printed on — and therefore the font it needs.
  final int page;

  /// The glyph stream, valid only in [page]'s font.
  final String glyphs;

  /// The word's plain Uthmani text.
  final String text;
}

/// Reads the bundled QCF pack: one page file at a time, plus the font manifest.
///
/// A page is read from the bundle on demand and kept in a small LRU, so moving
/// back and forth through a juz' costs no disk reads while a long session never
/// holds all 604 pages in memory. Nothing here touches the network.
class QcfData {
  /// Creates a reader over [bundle] (which tests can replace).
  QcfData({AssetBundle? bundle, this.cacheSize = 24})
    : _bundle = bundle ?? rootBundle;

  /// How many parsed pages are kept in memory.
  final int cacheSize;

  final AssetBundle _bundle;
  final LinkedHashMap<int, QcfPage> _cache = LinkedHashMap<int, QcfPage>();
  final Map<int, Future<QcfPage>> _loading = <int, Future<QcfPage>>{};

  Map<int, QcfFontEntry>? _fonts;

  /// The page at [page] (1..604).
  Future<QcfPage> page(int page) {
    if (page < 1 || page > kQcfPageCount) {
      throw ArgumentError.value(page, 'page', 'must be 1..$kQcfPageCount');
    }
    final cached = _cache.remove(page);
    if (cached != null) {
      _cache[page] = cached;
      return Future<QcfPage>.syncValue(cached);
    }
    final inFlight = _loading[page];
    if (inFlight != null) return inFlight;
    final future = _read(page);
    _loading[page] = future;
    return future.whenComplete(() => _loading.remove(page));
  }

  /// The page at [page] when it is already in memory, else null — for a build
  /// method that must not wait.
  QcfPage? pageIfLoaded(int page) => _cache[page];

  /// The words of one ayah, in reading order, gathered across the printed pages
  /// it actually sits on.
  ///
  /// [nearPage] is a page the caller knows prints the ayah (the page the member
  /// selected it on). An ayah is at most one printed page long, so the three
  /// pages around [nearPage] are the whole of it — and reading them is enough
  /// for an ayah the mushaf splits across two pages, which is why the tafsir
  /// sheet never shows half an ayah.
  Future<List<QcfAyahWord>> ayahWords(
    String location, {
    required int nearPage,
  }) async {
    final words = <QcfAyahWord>[];
    final first = (nearPage - 1).clamp(1, kQcfPageCount);
    final last = (nearPage + 1).clamp(1, kQcfPageCount);
    for (var number = first; number <= last; number++) {
      final parsed = await page(number);
      for (final line in parsed.lines) {
        for (final word in line.words) {
          if (word.isVerseEnd || word.location != location) continue;
          words.add(
            QcfAyahWord(page: number, glyphs: word.glyphs, text: word.text),
          );
        }
      }
    }
    return words;
  }

  /// The expected SHA-256 and size of every page font.
  Future<Map<int, QcfFontEntry>> fontManifest() async {
    final cached = _fonts;
    if (cached != null) return cached;
    final raw = await _bundle.loadString('assets/qcf/fonts.json');
    final json = jsonDecode(raw) as Map<String, Object?>;
    final fonts = json['fonts'] as Map<String, Object?>? ?? const {};
    final parsed = <int, QcfFontEntry>{};
    for (final entry in fonts.entries) {
      final value = entry.value! as Map<String, Object?>;
      parsed[int.parse(entry.key)] = QcfFontEntry(
        bytes: (value['bytes'] as num?)?.toInt() ?? 0,
        sha256: value['sha256'] as String? ?? '',
      );
    }
    _fonts = parsed;
    return parsed;
  }

  Future<QcfPage> _read(int page) async {
    final name =
        'assets/qcf/pages/page-${page.toString().padLeft(3, '0')}.json';
    final raw = await _bundle.loadString(name);
    final parsed = QcfPage.fromJson(jsonDecode(raw) as Map<String, Object?>);
    if (_cache.length >= cacheSize) _cache.remove(_cache.keys.first);
    _cache[page] = parsed;
    return parsed;
  }
}
