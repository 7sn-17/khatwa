import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/models/suggestion_stats.dart';
import 'package:khatwa/data/repositories/suggestions_repository.dart';
import 'package:khatwa/logic/providers/app_admin_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'suggestions_provider.g.dart';

/// The board's repository.
@Riverpod(keepAlive: true)
SuggestionsRepository suggestionsRepository(Ref ref) => SuggestionsRepository();

/// The three numbers on the top card.
///
/// Re-read after a write that changes the board (a post, a state change, a
/// delete) and never polled.
@riverpod
Future<SuggestionStats> suggestionStats(Ref ref) =>
    ref.watch(suggestionsRepositoryProvider).fetchStats();

/// Whether the app admin has turned admin mode on in the board.
///
/// It is part of the **read**, not only of the drawing: admin mode reads the
/// admin list, which is the one shape that carries the author. A member never
/// reaches this provider's value (the screen only flips it for an app admin),
/// and the server refuses the read to anyone else regardless.
@riverpod
class SuggestionsAdminMode extends _$SuggestionsAdminMode {
  @override
  bool build() => false;

  /// Turns admin mode on or off.
  ///
  /// The mode is a **drawing** switch now: the board's reads carry the author
  /// for an app admin either way (see `SuggestionsBoard._adminReads`), and this
  /// decides whether the cards show it.
  // ignore: use_setters_to_change_properties
  void set(bool value) => state = value;
}

/// The megaphone's badge: how many things on the board this member has not
/// seen yet.
///
/// One small integer read, never a poll and never a subscription: it is fetched
/// with the rest of today's screen, re-read after a write that could change it,
/// and answered when the board itself is opened (`SuggestionsScreen` calls
/// `markSeen()` and invalidates this).
@riverpod
Future<int> suggestionsUnseen(Ref ref) =>
    ref.watch(suggestionsRepositoryProvider).unseenCount();

/// Everything the board draws, in one place.
///
/// The active list and «تم تنفيذها» live together because a card can **move**
/// between them (a state change is exactly that move), and keeping them apart
/// would mean two controllers agreeing about one write. The stats stay in their
/// own provider (they are one small number read, and a like does not change
/// them).
class SuggestionsState {
  /// Creates one snapshot of the board.
  const SuggestionsState({
    this.active = const <Suggestion>[],
    this.done = const <Suggestion>[],
    this.sort = SuggestionSort.likes,
    this.hasMoreActive = false,
    this.hasMoreDone = false,
    this.loadingMoreActive = false,
    this.loadingMoreDone = false,
    this.saving = const <String>{},
  });

  /// The active list in the current order.
  final List<Suggestion> active;

  /// «تم تنفيذها», newest completion first.
  final List<Suggestion> done;

  /// The active list's order.
  final SuggestionSort sort;

  /// Whether the server has another page of active suggestions.
  final bool hasMoreActive;

  /// Whether the server has another page of implemented ones.
  final bool hasMoreDone;

  /// Whether a further active page is in flight.
  final bool loadingMoreActive;

  /// Whether a further implemented page is in flight.
  final bool loadingMoreDone;

  /// The ids whose admin write is in flight. Their controls are dead until the
  /// server answers, so two racing writes cannot land out of order.
  final Set<String> saving;

  /// The same snapshot with some fields replaced.
  SuggestionsState copyWith({
    List<Suggestion>? active,
    List<Suggestion>? done,
    SuggestionSort? sort,
    bool? hasMoreActive,
    bool? hasMoreDone,
    bool? loadingMoreActive,
    bool? loadingMoreDone,
    Set<String>? saving,
  }) => SuggestionsState(
    active: active ?? this.active,
    done: done ?? this.done,
    sort: sort ?? this.sort,
    hasMoreActive: hasMoreActive ?? this.hasMoreActive,
    hasMoreDone: hasMoreDone ?? this.hasMoreDone,
    loadingMoreActive: loadingMoreActive ?? this.loadingMoreActive,
    loadingMoreDone: loadingMoreDone ?? this.loadingMoreDone,
    saving: saving ?? this.saving,
  );
}

/// The board's lists and every write that changes them.
///
/// Writes are optimistic where the design says so (a like) and server-truth
/// where it says so (a state change, a delete: the card does not move until the
/// server agrees). A failure always restores exactly what was on screen and
/// rethrows, so the screen can say one sentence without inventing a state.
@riverpod
class SuggestionsBoard extends _$SuggestionsBoard {
  /// How many rows one batch reads. The list is light on purpose: 30 cards at a
  /// time keeps the free plan's reads small.
  static const int pageSize = 30;

  /// Which read this board makes: the public shape, or the admin one that
  /// carries the author. Every page, sort and refresh honours it.
  /// Whether this board's reads carry the author.
  ///
  /// Set by [build] from the app-admin flag alone — **not** from the screen's
  /// admin-mode toggle. The toggle is a drawing choice; the *read* must not
  /// depend on the order two providers resolve in, which is how the author row
  /// came back empty on the owner's phone (2026-12-16). A member never gets
  /// here true, and the server refuses the admin list to anyone else.
  bool _adminReads = false;

  bool get _asAdmin => _adminReads;

  @override
  Future<SuggestionsState> build() async {
    final repo = ref.watch(suggestionsRepositoryProvider);
    // The admin list is the one shape that carries the author, so an app admin
    // reads it whether or not admin mode is on; the cards decide whether to
    // draw the author (that is what the mode is for).
    var asAdmin = ref.watch(myAppAdminProvider).value ?? false;
    // Two small reads, one after the other: the active page, then the small
    // implemented list. Both are needed before the screen can be honest about
    // its two sections.
    List<Suggestion> active;
    List<Suggestion> done;
    try {
      active = await repo.fetchActive(asAdmin: asAdmin);
      done = await repo.fetchDone(asAdmin: asAdmin);
    } on Object {
      // An admin-only read that fails must never take the board down: this is a
      // member screen, and the author is a convenience on it. It degrades to
      // the public shape, anonymously, and the author comes back when the read
      // can be served (owner's report, 2026-12-16).
      if (!asAdmin) rethrow;
      asAdmin = false;
      active = await repo.fetchActive();
      done = await repo.fetchDone();
    }
    _adminReads = asAdmin;
    return SuggestionsState(
      active: active,
      done: done,
      hasMoreActive: active.length == pageSize,
      hasMoreDone: done.length == pageSize,
    );
  }

  /// Re-reads everything (pull-to-refresh, or after a write that needs the
  /// server's own order again). The old cards stay on screen until the new ones
  /// arrive, so the screen never flashes.
  Future<void> refresh() async {
    final repo = ref.read(suggestionsRepositoryProvider);
    final current = state.value;
    final sort = current?.sort ?? SuggestionSort.likes;
    final active = await repo.fetchActive(sort: sort, asAdmin: _asAdmin);
    final done = await repo.fetchDone(asAdmin: _asAdmin);
    state = AsyncValue<SuggestionsState>.data(
      SuggestionsState(
        active: active,
        done: done,
        sort: sort,
        hasMoreActive: active.length == pageSize,
        hasMoreDone: done.length == pageSize,
      ),
    );
  }

  /// Changes the order of the active list. The cards stay on screen while the
  /// new page is on its way — a sort is not a reason to empty the list.
  Future<void> setSort(SuggestionSort sort) async {
    final current = state.value;
    if (current == null || current.sort == sort) return;
    state = AsyncValue<SuggestionsState>.data(current.copyWith(sort: sort));
    final active = await ref
        .read(suggestionsRepositoryProvider)
        .fetchActive(sort: sort, asAdmin: _asAdmin);
    final now = state.value ?? current;
    state = AsyncValue<SuggestionsState>.data(
      now.copyWith(active: active, hasMoreActive: active.length == pageSize),
    );
  }

  /// Appends the next batch of active suggestions.
  Future<void> loadMoreActive() async {
    final current = state.value;
    if (current == null ||
        !current.hasMoreActive ||
        current.loadingMoreActive) {
      return;
    }
    state = AsyncValue<SuggestionsState>.data(
      current.copyWith(loadingMoreActive: true),
    );
    try {
      final next = await ref
          .read(suggestionsRepositoryProvider)
          .fetchActive(
            sort: current.sort,
            offset: current.active.length,
            asAdmin: _asAdmin,
          );
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        now.copyWith(
          active: <Suggestion>[...now.active, ...next],
          hasMoreActive: next.length == pageSize,
          loadingMoreActive: false,
        ),
      );
    } on Object {
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        now.copyWith(loadingMoreActive: false),
      );
      rethrow;
    }
  }

  /// Appends the next batch of implemented suggestions.
  Future<void> loadMoreDone() async {
    final current = state.value;
    if (current == null || !current.hasMoreDone || current.loadingMoreDone) {
      return;
    }
    state = AsyncValue<SuggestionsState>.data(
      current.copyWith(loadingMoreDone: true),
    );
    try {
      final next = await ref
          .read(suggestionsRepositoryProvider)
          .fetchDone(offset: current.done.length, asAdmin: _asAdmin);
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        now.copyWith(
          done: <Suggestion>[...now.done, ...next],
          hasMoreDone: next.length == pageSize,
          loadingMoreDone: false,
        ),
      );
    } on Object {
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        now.copyWith(loadingMoreDone: false),
      );
      rethrow;
    }
  }

  /// Adds or removes the caller's like.
  ///
  /// Optimistic on purpose: the heart and the number move at once, the server's
  /// own row replaces them a moment later, and a refusal puts the card back
  /// exactly as it was. The write names the **state the member means**
  /// (`!likedByMe`) rather than a flip, so a card whose view of the world is
  /// stale can no longer turn a tap into its opposite — which is exactly what
  /// happened on 2026-12-17, when the admin read forgot `liked_by_me` and every
  /// tap removed a like the member still had. The re-sort is not done here —
  /// the screen waits ~520 ms first, so the card does not jump out from under
  /// the finger.
  ///
  /// A like belongs to **any** suggestion the member can see, «تم تنفيذها»
  /// included: the server allows it (its only condition is "not deleted"), the
  /// card draws the pill there too, so this must not silently drop the tap. It
  /// used to search only [SuggestionsState.active] and return early otherwise —
  /// which made every implemented card's like do nothing at all (owner's
  /// report, 2026-12-13). The card is updated in whichever list it lives in,
  /// and the done list is never re-ordered: a position in like order means
  /// nothing once a suggestion ships.
  Future<void> like(Suggestion target) async {
    final current = state.value;
    if (current == null) return;
    final inDone = current.done.any((s) => s.id == target.id);
    final list = inDone ? current.done : current.active;
    final at = list.indexWhere((s) => s.id == target.id);
    // Not loaded at all (a stale tap after a refresh): nothing to do.
    if (at < 0) return;
    final before = list[at];

    final wanted = !before.likedByMe;
    final next = wanted
        ? before.likesCount + 1
        : (before.likesCount > 0 ? before.likesCount - 1 : 0);
    final flipped = before.copyWith(likedByMe: wanted, likesCount: next);
    state = AsyncValue<SuggestionsState>.data(
      _place(current, before.id, flipped, inDone: inDone),
    );
    try {
      final settled = await ref
          .read(suggestionsRepositoryProvider)
          .setLike(before.id, liked: wanted);
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        _place(now, settled.id, settled, inDone: inDone),
      );
    } on Object {
      final now = state.value ?? current;
      state = AsyncValue<SuggestionsState>.data(
        _place(now, before.id, before, inDone: inDone),
      );
      rethrow;
    }
  }

  /// The snapshot with one card replaced, in the list it belongs to.
  static SuggestionsState _place(
    SuggestionsState snapshot,
    String id,
    Suggestion card, {
    required bool inDone,
  }) {
    final list = inDone ? snapshot.done : snapshot.active;
    final at = list.indexWhere((s) => s.id == id);
    if (at < 0) return snapshot;
    final replaced = _replace(list, at, card);
    return inDone
        ? snapshot.copyWith(done: replaced)
        : snapshot.copyWith(active: replaced);
  }

  /// Re-orders the loaded active list by likes after a like settles, keeping
  /// the server's own tie order (the list was newest-first among equal counts,
  /// and a stable sort preserves it).
  void resortLikes() {
    final current = state.value;
    if (current == null || current.sort != SuggestionSort.likes) return;
    final indexed = current.active.indexed.toList()
      ..sort((a, b) {
        final byLikes = b.$2.likesCount.compareTo(a.$2.likesCount);
        if (byLikes != 0) return byLikes;
        return a.$1.compareTo(b.$1);
      });
    state = AsyncValue<SuggestionsState>.data(
      current.copyWith(
        active: <Suggestion>[for (final entry in indexed) entry.$2],
      ),
    );
  }

  /// Puts a freshly posted suggestion in its place without a reload. It has no
  /// likes yet, so it sits where the server's order would put it among the
  /// zero-like suggestions.
  void insert(Suggestion suggestion) {
    final current = state.value;
    if (current == null) return;
    final active = <Suggestion>[...current.active];
    if (current.sort == SuggestionSort.newest) {
      active.insert(0, suggestion);
    } else {
      var at = active.indexWhere((s) => s.likesCount == 0);
      if (at < 0) at = active.length;
      active.insert(at, suggestion);
    }
    state = AsyncValue<SuggestionsState>.data(current.copyWith(active: active));
    ref.invalidate(suggestionStatsProvider);
  }

  /// Moves a suggestion to a new state (the app admin only).
  ///
  /// The result is the server's row, and the card crosses between the two lists
  /// exactly as its new state says. A refusal changes nothing.
  Future<Suggestion> setStatus(
    Suggestion target,
    SuggestionStatus status,
  ) async {
    _setSaving(target.id, true);
    try {
      final updated = await ref
          .read(suggestionsRepositoryProvider)
          .setStatus(target.id, status);
      _applyUpdate(updated);
      ref.invalidate(suggestionStatsProvider);
      return updated;
    } finally {
      _setSaving(target.id, false);
    }
  }

  /// Answers a suggestion in public (the app admin only).
  ///
  /// The reply is the board's own voice: every member's card shows it after
  /// this, which is why the server owns its shape (one paragraph, ≤ 500
  /// characters) and why it is not the same thing as the state control.
  Future<Suggestion> reply(Suggestion target, String text) async {
    _setSaving(target.id, true);
    try {
      final updated = await ref
          .read(suggestionsRepositoryProvider)
          .reply(target.id, text);
      _applyUpdate(updated);
      return updated;
    } finally {
      _setSaving(target.id, false);
    }
  }

  /// Soft-deletes a suggestion (the app admin only) and returns where it was,
  /// so the undo can put it back in the same place.
  ///
  /// **The delete is the write; the refresh is not.** If the row is gone and
  /// the re-read then fails — a dropped connection, a slow mirror — the member
  /// must be told the truth (it was deleted), not shown an error for the wrong
  /// thing (owner's report, 2026-12-16). The card leaves the list at once, and
  /// the board is re-read when it next can be.
  Future<SuggestionLocation> delete(Suggestion target) async {
    await ref.read(suggestionsRepositoryProvider).delete(target.id);
    final current = state.value;
    var location = const SuggestionLocation(done: false, index: 0);
    if (current != null) {
      final activeAt = current.active.indexWhere((s) => s.id == target.id);
      final doneAt = current.done.indexWhere((s) => s.id == target.id);
      location = activeAt >= 0
          ? SuggestionLocation(done: false, index: activeAt)
          : SuggestionLocation(done: true, index: doneAt < 0 ? 0 : doneAt);
      // Take the card out at once: the server already accepted the delete.
      state = AsyncValue<SuggestionsState>.data(
        current.copyWith(
          active: <Suggestion>[
            for (final item in current.active)
              if (item.id != target.id) item,
          ],
          done: <Suggestion>[
            for (final item in current.done)
              if (item.id != target.id) item,
          ],
        ),
      );
    }
    try {
      await refresh();
    } on Object {
      // The delete stands; the list will be re-read when it next can be.
    }
    ref.invalidate(suggestionStatsProvider);
    return location;
  }

  /// Brings a deleted suggestion back with its state and its likes.
  Future<void> restore(Suggestion target, SuggestionLocation location) async {
    final restored = await ref
        .read(suggestionsRepositoryProvider)
        .restore(target.id);
    final current = state.value;
    if (current == null) return;
    final active = <Suggestion>[...current.active];
    final done = <Suggestion>[...current.done];
    if (restored.status == SuggestionStatus.done) {
      final at = location.done ? location.index : 0;
      done.insert(_bounded(at, done.length), restored);
    } else {
      final at = location.done ? active.length : location.index;
      active.insert(_bounded(at, active.length), restored);
    }
    state = AsyncValue<SuggestionsState>.data(
      current.copyWith(active: active, done: done),
    );
    ref.invalidate(suggestionStatsProvider);
  }

  /// Dims a card while its state write is in flight, so it cannot be tapped
  /// twice.
  void _setSaving(String id, bool on) {
    final current = state.value;
    if (current == null) return;
    final next = <String>{...current.saving};
    if (on) {
      next.add(id);
    } else {
      next.remove(id);
    }
    state = AsyncValue<SuggestionsState>.data(current.copyWith(saving: next));
  }

  /// Puts the server's row in the right list — active if it is not implemented,
  /// the implemented list if it is — and takes it out of the other one.
  void _applyUpdate(Suggestion updated) {
    final current = state.value;
    if (current == null) return;
    final activeAt = current.active.indexWhere((s) => s.id == updated.id);
    final doneAt = current.done.indexWhere((s) => s.id == updated.id);
    final index = activeAt >= 0 ? activeAt : doneAt;
    final active = <Suggestion>[...current.active];
    final done = <Suggestion>[...current.done];
    if (activeAt >= 0) active.removeAt(activeAt);
    if (doneAt >= 0) done.removeAt(doneAt);
    if (updated.status == SuggestionStatus.done) {
      done.insert(0, updated);
    } else {
      active.insert(_bounded(index, active.length), updated);
    }
    state = AsyncValue<SuggestionsState>.data(
      current.copyWith(active: active, done: done),
    );
  }

  /// An insert index that is always inside the list, so a stale index can never
  /// throw mid-write.
  static int _bounded(int index, int length) =>
      index < 0 ? 0 : (index > length ? length : index);

  static List<Suggestion> _replace(
    List<Suggestion> list,
    int index,
    Suggestion value,
  ) {
    final copy = <Suggestion>[...list];
    copy[index] = value;
    return copy;
  }
}

/// Where a card was when it was deleted, for the undo.
class SuggestionLocation {
  /// Creates one location.
  const SuggestionLocation({required this.done, required this.index});

  /// Whether it came from the implemented list.
  final bool done;

  /// Its index in that list.
  final int index;
}
