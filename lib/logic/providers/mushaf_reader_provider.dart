import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/logic/services/mushaf_prefs_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'mushaf_reader_provider.g.dart';

/// The device-local mushaf store (bookmarks, last-read page).
///
/// Kept alive like [`sharedPreferences`] under it: both notifiers below are
/// `keepAlive`, and a `keepAlive` provider may only read other `keepAlive`
/// providers.
@Riverpod(keepAlive: true)
MushafPrefsStore mushafPrefsStore(Ref ref) =>
    MushafPrefsStore(ref.watch(sharedPreferencesProvider));

/// The pages the user has bookmarked on this device, ascending.
///
/// Empty until the user saves one: there are no seeded bookmarks. The
/// store is the only source, so a restart keeps exactly what was saved.
///
/// A bookmark is the device's own convenience, not data the server owns:
/// the mushaf is fully local and offline-first, so there is nothing to
/// sync and no request to make.
@Riverpod(keepAlive: true)
class MushafBookmarks extends _$MushafBookmarks {
  @override
  List<int> build() => ref.watch(mushafPrefsStoreProvider).loadBookmarks();

  /// Saves [page] as a bookmark.
  Future<void> add(int page) async {
    await ref.read(mushafPrefsStoreProvider).addBookmark(page);
    state = ref.read(mushafPrefsStoreProvider).loadBookmarks();
  }

  /// Removes [page] from the bookmarks.
  Future<void> remove(int page) async {
    await ref.read(mushafPrefsStoreProvider).removeBookmark(page);
    state = ref.read(mushafPrefsStoreProvider).loadBookmarks();
  }

  /// Saves [page] when it is not bookmarked, removes it when it is.
  Future<void> toggle(int page) =>
      state.contains(page) ? remove(page) : add(page);
}

/// The last page the reader was on, or null when nothing was stored yet.
///
/// Null means no position has ever been stored, so the hero falls back to
/// page 1 — a real page (سورة الفاتحة) — rather than claiming a position
/// that was never read. A reading position is the device's own
/// convenience, not data the server owns.
@Riverpod(keepAlive: true)
class MushafReadingPosition extends _$MushafReadingPosition {
  @override
  int? build() => ref.watch(mushafPrefsStoreProvider).readLastPage();

  /// Records [page] (clamped to a real page) as the last page read.
  Future<void> setPage(int page) async {
    final clamped = page.clamp(1, AppConstants.totalMushafPages);
    state = clamped;
    await ref.read(mushafPrefsStoreProvider).writeLastPage(clamped);
  }
}
