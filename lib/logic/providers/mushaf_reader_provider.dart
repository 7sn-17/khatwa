import 'dart:async';

import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/core/time/damascus_time.dart';
import 'package:khatwa/data/repositories/reading_position_repository.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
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

/// The account's reading position (the two private RPCs).
@Riverpod(keepAlive: true)
ReadingPositionRepository readingPositionRepository(Ref ref) =>
    ReadingPositionRepository();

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

/// The ayahs bookmarked on this device, in the order they were saved.
///
/// A page bookmark is "come back to this page"; this is "come back to this
/// verse", which is what a member wants after reading a tafsir or while
/// memorising. Device-local exactly like the pages, so nothing is synced and no
/// request is made.
@Riverpod(keepAlive: true)
class MushafAyahBookmarks extends _$MushafAyahBookmarks {
  @override
  List<String> build() =>
      ref.watch(mushafPrefsStoreProvider).loadAyahBookmarks();

  /// Saves the ayah [location] (`surah:ayah`).
  Future<void> add(String location) async {
    await ref.read(mushafPrefsStoreProvider).addAyahBookmark(location);
    state = ref.read(mushafPrefsStoreProvider).loadAyahBookmarks();
  }

  /// Removes the ayah [location].
  Future<void> remove(String location) async {
    await ref.read(mushafPrefsStoreProvider).removeAyahBookmark(location);
    state = ref.read(mushafPrefsStoreProvider).loadAyahBookmarks();
  }

  /// Saves [location] when it is not bookmarked, removes it when it is.
  Future<void> toggle(String location) =>
      state.contains(location) ? remove(location) : add(location);

  /// Marks every ayah of [locations] — the floating bar's «علامة» — clearing
  /// them all instead when every one is already saved.
  Future<void> toggleAll(Iterable<String> locations) async {
    final list = locations.toList();
    if (list.isEmpty) return;
    final allSaved = list.every(state.contains);
    final store = ref.read(mushafPrefsStoreProvider);
    for (final location in list) {
      if (allSaved) {
        await store.removeAyahBookmark(location);
      } else {
        await store.addAyahBookmark(location);
      }
    }
    state = store.loadAyahBookmarks();
  }
}

/// Chooses the page a resume-style opening starts on.
///
/// [savedPage] is the **computed reading position** — the last page that
/// actually completed its 25-second dwell and was counted — never the last
/// page merely browsed to. [savedScope] / [currentScope] keep a wird or
/// mazayada counted page attached to its own assignment; a page counted in an
/// older assignment (new day, switched group, new khatmah) cannot make a fresh
/// wird open somewhere other than its own start.
///
/// On a new Damascus day, a saved page before today's wird start is a page
/// already finished yesterday, so the reader opens at today's start instead.
/// A page saved today is kept, including a deliberate backward re-read.
int resolveReaderStartPage({
  required int? savedPage,
  required DateTime? savedAt,
  required int fallbackPage,
  required List<int> wirdPages,
  required DateTime now,
  String? savedScope,
  String? currentScope,
}) {
  int clamp(int page) => page.clamp(1, AppConstants.totalMushafPages);
  var firstWird = 0;
  var lastWird = 0;
  if (wirdPages.isNotEmpty) {
    firstWird = wirdPages.reduce((a, b) => a < b ? a : b);
    lastWird = wirdPages.reduce((a, b) => a > b ? a : b);
  }
  int fallback() {
    final value = clamp(fallbackPage);
    if (wirdPages.isNotEmpty && (value < firstWird || value > lastWird)) {
      return firstWird;
    }
    return value;
  }

  if (savedPage == null) return fallback();
  final saved = clamp(savedPage);
  // A counted page belongs to one assignment. If the member now opened a
  // different wird (new day/group/khatmah), no page of this wird has been
  // counted yet, so its own start is the honest answer. A free-reading page
  // (`free`) is global and keeps the existing rules below.
  final scopedAssignment =
      savedScope != null && savedScope != 'free' && currentScope != null;
  if (scopedAssignment && savedScope != currentScope) {
    return fallback();
  }
  if (wirdPages.isNotEmpty) {
    final sameDay =
        savedAt != null &&
        DamascusTime.dayKey(savedAt) == DamascusTime.dayKey(now);
    if (!sameDay && saved < firstWird) return firstWird;
  }
  return saved;
}

/// The page the member was last shown — **one** position for every way into the
/// reader: the wird, a mazayada session, a surah jump, plain navigation (owner,
/// 2026-12-13).
///
/// The **device answers first** (cache-first): the page on this phone is what
/// the reader opens on, with no waiting for anyone. The **account** is asked
/// once, behind that first frame — a newer page there is adopted (another
/// device got further), and a newer page here is handed over. Whatever the page
/// is, it is the page the member is *looking at*: the last one displayed wins,
/// backward navigation included, and nothing here is a daily reset.
///
/// Whenever the page actually changes, the local record is written at once and
/// the account is told in the background: a request never delays a page turn,
/// and a failure leaves the value on the device, marked pending, for the next
/// navigation or the next session.
/// The computed reading position: the last page that completed its 25-second
/// dwell and was counted, never a page only flipped past. Browsing is the
/// separate, device-local [MushafBrowsingPosition].
@Riverpod(keepAlive: true)
class MushafReadingPosition extends _$MushafReadingPosition {
  String? _userId;
  bool _disposed = false;

  /// The reconcile that [build] started, so a caller can wait for the account's
  /// answer without any of its own logic.
  Future<void> _reconciling = Future<void>.value();

  @override
  int? build() {
    ref.onDispose(() => _disposed = true);
    // Watching the account is what makes a switch load the right page: the
    // provider rebuilds for the new member, reads their own local record and
    // asks their own position.
    final userId = ref.watch(currentUserProvider)?.id;
    _userId = userId;
    if (userId == null) return null;
    final store = ref.watch(mushafPrefsStoreProvider);
    final stored = store.readPosition(userId);
    if (stored != null && stored.scope == null) {
      // A pre-separation record was moved on every page turn, so it is the
      // last browsed page, not proof of a counted read. Keep it for «تابع من
      // حيث وقفت» and let «اقرأ الآن» start from the wird's own beginning.
      if (store.readBrowsing(userId) == null) {
        unawaited(store.writeBrowsing(userId, stored.page));
      }
      unawaited(store.removePosition(userId));
      _reconciling = _reconcile();
      return null;
    }
    // Behind the first frame, never in front of it.
    _reconciling = _reconcile();
    return stored?.page;
  }

  /// The position once the account has answered (or could not be reached), for
  /// the one case that needs it: a device that had **no** position of its own,
  /// where the account's page is the truth and the caller should open on it.
  Future<int?> reconciled() => _reconciling.then((_) => state);

  /// The local record (page, moment, pending flag), or null when this account
  /// has never had a position on this device.
  StoredReadingPosition? cachedRecord() {
    final userId = _userId;
    if (userId == null) return null;
    return ref.read(mushafPrefsStoreProvider).readPosition(userId);
  }

  /// Records the page the member is now looking at.
  ///
  /// Opening the reader on the page that is already saved is **not** a
  /// navigation: nothing is written, so reopening can never move the moment (or
  /// the position) around.
  Future<void> setPage(int page, {String scope = 'free'}) async {
    final clamped = page.clamp(1, AppConstants.totalMushafPages);
    final userId = _userId;
    if (userId == null) {
      // No account to hold it: the reader still works, and nothing is claimed.
      state = clamped;
      return;
    }
    final existing = ref.read(mushafPrefsStoreProvider).readPosition(userId);
    if (state == clamped &&
        existing?.page == clamped &&
        existing?.scope == scope &&
        !(existing?.pending ?? false)) {
      return;
    }
    final at = DateTime.now();
    state = clamped;
    final record = StoredReadingPosition(
      page: clamped,
      updatedAt: at,
      pending: true,
      scope: scope,
    );
    await ref.read(mushafPrefsStoreProvider).writePosition(userId, record);
    await _push(userId, record);
  }

  /// Saves the page on every exit (reader back/close, app pause, dispose).
  ///
  /// Unlike [setPage], this always writes a fresh moment even when the page did
  /// not change, so the account's newest position is the device the member just
  /// left. The local write is awaited; the upload is fired immediately and a
  /// failure leaves the record pending for reconnect/next launch.
  Future<void> saveNow(
    int page, {
    bool waitForUpload = true,
    String scope = 'free',
  }) async {
    final clamped = page.clamp(1, AppConstants.totalMushafPages);
    final userId = _userId;
    state = clamped;
    if (userId == null) return;
    final at = DateTime.now();
    final record = StoredReadingPosition(
      page: clamped,
      updatedAt: at,
      pending: true,
      scope: scope,
    );
    await ref.read(mushafPrefsStoreProvider).writePosition(userId, record);
    if (waitForUpload) {
      await _push(userId, record);
    } else {
      unawaited(_push(userId, record));
    }
  }

  /// Retries an unsent local position after the connection returns.
  Future<void> flushPending() async {
    final userId = _userId;
    if (userId == null) return;
    final local = ref.read(mushafPrefsStoreProvider).readPosition(userId);
    if (local == null || !local.pending || local.updatedAt == null) return;
    await _push(userId, local);
  }

  /// Hands [record] to the account, and adopts what the account holds when it
  /// turns out to be newer.
  Future<void> _push(String userId, StoredReadingPosition record) async {
    final at = record.updatedAt;
    if (at == null) return;
    final store = ref.read(mushafPrefsStoreProvider);
    try {
      final saved = await ref
          .read(readingPositionRepositoryProvider)
          .save(page: record.page, at: at, scope: record.scope);
      if (_disposed || userId != _userId) return;
      if (saved != null && saved.scope == null) {
        // A legacy row from before counted-reading separation won by time;
        // it is unproven browsing, so do not adopt it as a computed position.
        return;
      }
      if (saved != null &&
          (saved.page != record.page ||
              readingPositionTakesAccount(
                localAt: at,
                accountAt: saved.updatedAt,
              ))) {
        // Another device was further along: the account's page wins.
        final adopted = StoredReadingPosition(
          page: saved.page,
          updatedAt: saved.updatedAt,
          scope: saved.scope,
        );
        await store.writePosition(userId, adopted);
        if (!_disposed) state = adopted.page;
        return;
      }
      await store.writePosition(
        userId,
        StoredReadingPosition(
          page: record.page,
          updatedAt: saved?.updatedAt ?? at,
          scope: record.scope,
        ),
      );
    } on Object {
      // Offline (or a refusal): the value stays on the device — marked pending
      // by the write above — and goes up at the next navigation or session.
    }
  }

  /// Asks the account once: adopt a newer page, or hand ours over.
  Future<void> _reconcile() async {
    final userId = _userId;
    if (userId == null) return;
    final store = ref.read(mushafPrefsStoreProvider);
    final local = store.readPosition(userId);
    try {
      final account = await ref.read(readingPositionRepositoryProvider).fetch();
      if (_disposed || userId != _userId) return;
      if (account == null || account.scope == null) {
        // No computed position on the account (or a legacy unproven one): ours
        // is handed over if it exists; otherwise the caller opens the fallback.
        if (local == null) return;
        await _push(
          userId,
          StoredReadingPosition(
            page: local.page,
            updatedAt: local.updatedAt ?? DateTime.now(),
            scope: local.scope,
          ),
        );
        return;
      }
      if (readingPositionTakesAccount(
        localAt: local?.updatedAt,
        accountAt: account.updatedAt,
      )) {
        final adopted = StoredReadingPosition(
          page: account.page,
          updatedAt: account.updatedAt,
          scope: account.scope,
        );
        await store.writePosition(userId, adopted);
        if (!_disposed) state = adopted.page;
        return;
      }
      if (local == null) return;
      // Ours wins, or the account knows nothing: the account should hold it.
      final accountHoldsThis =
          account.page == local.page &&
          account.scope == local.scope &&
          !local.pending;
      if (accountHoldsThis) return;
      await _push(
        userId,
        StoredReadingPosition(
          page: local.page,
          updatedAt: local.updatedAt ?? DateTime.now(),
          scope: local.scope,
        ),
      );
    } on Object {
      // Offline: the device's value stands, and the queue waits for the next
      // navigation or the next session.
    }
  }
}

/// The device-local browsing position: the last page turned to/stopped on,
/// even briefly. It never drives «اقرأ الآن», the wird pointer, points or the
/// account reading position; only the Mushaf tab's «تابع من حيث وقفت» uses it.
@Riverpod(keepAlive: true)
class MushafBrowsingPosition extends _$MushafBrowsingPosition {
  String? _userId;

  @override
  int? build() {
    final userId = ref.watch(currentUserProvider)?.id;
    _userId = userId;
    if (userId == null) return null;
    return ref.watch(mushafPrefsStoreProvider).readBrowsing(userId);
  }

  /// Records [page] as the last browsed page (local only).
  Future<void> setPage(int page) async {
    final clamped = page.clamp(1, AppConstants.totalMushafPages);
    final userId = _userId ?? ref.read(currentUserProvider)?.id;
    if (userId == null) {
      state = clamped;
      return;
    }
    if (state != clamped) state = clamped;
    await ref.read(mushafPrefsStoreProvider).writeBrowsing(userId, clamped);
  }
}
