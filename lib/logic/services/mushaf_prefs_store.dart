import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The reading position as this device holds it.
///
/// [updatedAt] is when the member turned to that page, and it is what decides
/// between this device's value and the account's (see
/// `readingPositionTakesAccount`). It is null for a value that predates the
/// account position — the mushaf's own device-only note, or a backup restored
/// onto a new phone — and an undated value always yields to the account: a page
/// that never left the device cannot claim to be newer than one that did.
class StoredReadingPosition {
  /// Creates a stored position.
  const StoredReadingPosition({
    required this.page,
    this.updatedAt,
    this.pending = false,
    this.scope,
  });

  /// Decodes a stored record.
  factory StoredReadingPosition.fromJson(Map<String, Object?> json) =>
      StoredReadingPosition(
        page: (json['page']! as num).toInt(),
        updatedAt: json['updatedAt'] == null
            ? null
            : DateTime.parse(json['updatedAt']! as String),
        pending: (json['pending'] as bool?) ?? false,
        scope: json['scope'] as String?,
      );

  /// The page the member was on.
  final int page;

  /// When they turned to it, or null for a value with no moment of its own.
  final DateTime? updatedAt;

  /// Whether the account has yet to hear about it.
  final bool pending;

  /// The reading context of the counted page: assignment id or `free`.
  final String? scope;

  /// Whether this value carries a moment that can be compared.
  bool get isDated => updatedAt != null;

  /// Encodes the record for local storage.
  Map<String, Object?> toJson() => <String, Object?>{
    'page': page,
    if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
    'pending': pending,
    if (scope != null) 'scope': scope,
  };
}

/// The device's own mushaf state: the saved bookmarks and the reading position.
///
/// The bookmarks are the device's own convenience and stay here. The **reading
/// position** is the account's too (it is what «اقرأ الآن» opens on, on any
/// device), so this is its local half: the page on this phone, the moment the
/// member turned to it, and whether the account has heard about it yet. Every
/// account gets its own record — a position is not a device-wide fact, and two
/// accounts on one phone must never see each other's page.
class MushafPrefsStore {
  /// Creates a store over the app's preferences.
  MushafPrefsStore(this._preferences);

  final SharedPreferences _preferences;

  static const String _bookmarksKey = 'mushaf_bookmarks_v1';

  /// The saved **ayahs** (`surah:ayah`), a newer list beside the pages.
  static const String _ayahBookmarksKey = 'mushaf_ayah_bookmarks_v1';

  /// The device-only page kept before positions became per account (and before
  /// they were synced at all).
  static const String _legacyPageKey = 'mushaf_last_page_v1';

  /// Whether the legacy value has already been handed to an account.
  static const String _legacyMigratedKey = 'mushaf_position_migrated_v1';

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

  /// The bookmarked **ayahs** (`surah:ayah`), in the order they were saved.
  ///
  /// A page bookmark says "come back to this page"; an ayah bookmark says
  /// "come back to this verse", which is what a member reading a tafsir or a
  /// long surah actually wants. Both are the device's own, and both live here.
  List<String> loadAyahBookmarks() {
    final raw = _preferences.getStringList(_ayahBookmarksKey);
    if (raw == null) return <String>[];
    return <String>[
      for (final item in raw)
        if (_isLocation(item)) item,
    ];
  }

  /// Saves the ayah [location] as a bookmark.
  Future<void> addAyahBookmark(String location) async {
    final saved = loadAyahBookmarks();
    if (saved.contains(location)) return;
    await _writeAyahBookmarks(<String>[...saved, location]);
  }

  /// Removes the ayah [location] from the bookmarks.
  Future<void> removeAyahBookmark(String location) async {
    final saved = loadAyahBookmarks();
    if (!saved.contains(location)) return;
    await _writeAyahBookmarks(<String>[...saved]..remove(location));
  }

  /// Whether [value] looks like `surah:ayah` with real numbers.
  static bool _isLocation(String value) {
    final parts = value.split(':');
    if (parts.length != 2) return false;
    final surah = int.tryParse(parts[0]);
    final ayah = int.tryParse(parts[1]);
    return surah != null && ayah != null && surah >= 1 && ayah >= 1;
  }

  Future<void> _writeAyahBookmarks(Iterable<String> locations) =>
      _preferences.setStringList(_ayahBookmarksKey, locations.toSet().toList());

  /// The position this device holds for [userId], or null when it holds none.
  ///
  /// The **first** account to ask inherits the value this device kept before
  /// positions were per account — that is where the member's page really was,
  /// and dropping it would move them backwards on the upgrade. Only the first:
  /// the old key was device-wide, and handing it to every account that ever
  /// signs in here would be exactly the leak the per-account record removes.
  StoredReadingPosition? readPosition(String userId) {
    final raw = _preferences.getString(_positionKey(userId));
    if (raw != null) {
      try {
        return StoredReadingPosition.fromJson(
          jsonDecode(raw) as Map<String, Object?>,
        );
      } on Object {
        // A corrupted record is dropped rather than wedging the reader; the
        // account's own position still answers.
        unawaited(_preferences.remove(_positionKey(userId)));
        return null;
      }
    }
    if (_preferences.getBool(_legacyMigratedKey) ?? false) return null;
    final legacy = _preferences.getInt(_legacyPageKey);
    if (legacy == null) return null;
    // Undated on purpose: the member's page, but with no moment to defend —
    // the account wins if it has one.
    final inherited = StoredReadingPosition(page: legacy);
    unawaited(_write(userId, inherited));
    unawaited(_preferences.setBool(_legacyMigratedKey, true));
    return inherited;
  }

  /// Records [position] for [userId].
  Future<void> writePosition(String userId, StoredReadingPosition position) =>
      _write(userId, position);

  Future<void> _write(String userId, StoredReadingPosition position) =>
      _preferences.setString(
        _positionKey(userId),
        jsonEncode(position.toJson()),
      );

  static String _positionKey(String userId) => 'mushaf_position_v1:$userId';

  /// The device's own browsing position (last page turned to/stopped on).
  ///
  /// This is deliberately separate from the computed reading position: a fast
  /// flip through pages changes what «تابع من حيث وقفت» offers on this phone,
  /// never what «اقرأ الآن» opens or the wird/points account for.
  int? readBrowsing(String userId) =>
      _preferences.getInt('mushaf_browse_v1:$userId');

  /// Records the last browsed page for [userId] on this device.
  Future<void> writeBrowsing(String userId, int page) =>
      _preferences.setInt('mushaf_browse_v1:$userId', page);

  /// Drops a legacy reading position after moving it to browsing.
  Future<void> removePosition(String userId) =>
      _preferences.remove(_positionKey(userId));

  Future<void> _writeBookmarks(Iterable<int> pages) =>
      _preferences.setStringList(_bookmarksKey, [
        for (final page in pages.toSet().toList()..sort()) jsonEncode(page),
      ]);
}
