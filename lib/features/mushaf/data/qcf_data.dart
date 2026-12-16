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
