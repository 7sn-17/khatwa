import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show FontLoader;

/// Loads a page's font into the engine, once.
///
/// A glyph is meaningful only in the font of its own page, so every page gets
/// its own family (`QCF_P002`) and a page is never drawn in another's.
///
/// Flutter has **no unload**: a family stays in the engine for the life of the
/// process. The rule is therefore to load a font only for a page that is
/// actually rendered — the page on screen and its neighbours — and never for a
/// list, a grid or a thumbnail.
class QcfFontLoader {
  /// Creates a loader over a source of raw TTF bytes.
  QcfFontLoader(this._bytesOf);

  /// Fetches the raw TTF of a page, or null when it is not available.
  final Future<Uint8List?> Function(int page) _bytesOf;

  final Set<int> _loaded = <int>{};
  final Map<int, Future<bool>> _loading = <int, Future<bool>>{};
  int _loadedBytes = 0;

  /// Raw TTF bytes registered in the engine by this loader.
  ///
  /// Flutter has no font unload, so this is cumulative for the process; it
  /// exists to measure long reading sessions honestly.
  int get loadedBytes => _loadedBytes;

  /// The engine family name of [page]'s font.
  static String familyOf(int page) => 'QCF_P${page.toString().padLeft(3, '0')}';

  /// Whether [page]'s font is already in the engine.
  bool isLoaded(int page) => _loaded.contains(page);

  /// How many page families this process has registered.
  int get loadedCount => _loaded.length;

  /// Makes sure [page]'s font is loaded, answering whether it now is.
  Future<bool> ensure(int page) {
    if (_loaded.contains(page)) return Future<bool>.syncValue(true);
    final inFlight = _loading[page];
    if (inFlight != null) return inFlight;
    final future = _load(page);
    _loading[page] = future;
    return future.whenComplete(() => _loading.remove(page));
  }

  Future<bool> _load(int page) async {
    final bytes = await _bytesOf(page);
    if (bytes == null) return false;
    try {
      final loader = FontLoader(familyOf(page))
        ..addFont(Future<ByteData>.syncValue(ByteData.sublistView(bytes)));
      await loader.load();
      _loaded.add(page);
      _loadedBytes += bytes.length;
      return true;
    } on Object {
      return false;
    }
  }
}
