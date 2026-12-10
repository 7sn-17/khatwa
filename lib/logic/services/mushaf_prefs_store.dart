import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The device's own mushaf state: the saved bookmarks and the last page
/// the reader was on.
///
/// A reading position and a bookmark are the device's own convenience, not
/// data the server owns: the mushaf is fully local and offline-first, so
/// there is nothing to sync and no request to make.
class MushafPrefsStore {
  /// Creates a store over the app's preferences.
  MushafPrefsStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _bookmarksKey = 'mushaf_bookmarks_v1';
  static const String _lastPageKey = 'mushaf_last_page_v1';

  /// The bookmarked pages, ascending. Empty until the user saves one.
  List<int> loadBookmarks() {
    final raw = _preferences.getStringList(_bookmarksKey) ?? const <String>[];
    final pages = <int>[];
    for (final item in raw) {
      try {
        final value = jsonDecode(item);
        if (value is int) pages.add(value);
      } on Object {
        // Ignore one corrupted entry rather than losing the rest.
      }
    }
    return pages..sort();
  }

  /// Saves [page] as a bookmark.
  Future<void> addBookmark(int page) =>
      _writeBookmarks(<int>{...loadBookmarks(), page});

  /// Removes [page] from the bookmarks.
  Future<void> removeBookmark(int page) =>
      _writeBookmarks(loadBookmarks()..remove(page));

  /// The last page the reader was on, or null when it was never read here.
  int? readLastPage() => _preferences.getInt(_lastPageKey);

  /// Persists [page] as the last page the reader was on.
  Future<void> writeLastPage(int page) =>
      _preferences.setInt(_lastPageKey, page);

  Future<void> _writeBookmarks(Iterable<int> pages) =>
      _preferences.setStringList(_bookmarksKey, [
        for (final page in pages.toSet().toList()..sort()) jsonEncode(page),
      ]);
}
