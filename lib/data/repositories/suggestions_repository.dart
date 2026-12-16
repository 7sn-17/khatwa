import 'dart:convert';

import 'package:khatwa/core/errors/suggestion_exception.dart';
import 'package:khatwa/data/models/suggestion.dart';
import 'package:khatwa/data/models/suggestion_stats.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The «رأيك مسموع» board's one door to Supabase.
///
/// Deliberately thin: every method is one RPC and nothing else, because the
/// server owns the whole contract — the text rules, the daily limit, the like
/// counter, and who may change a state or delete. This class never decides
/// permission; it only carries the server's answer, or its named refusal.
///
/// The «رأيك مسموع» board's one door to Supabase.
///
/// No public read returns a sender: the shape has none. That is why there is no
/// author lookup, no avatar fetch and no join anywhere here — the feature costs
/// fewer queries *because* it has no identity.
///
/// The **app admin** is the one exception, and it is the server's own: admin
/// mode reads `admin_list_suggestions`, which carries the author, guarded
/// by the `forbidden` check. Nothing here decides that; [fetchActive] and
/// [fetchDone] take the flag and the server answers.
class SuggestionsRepository {
  /// One page of the active list, in the requested order.
  ///
  /// [asAdmin] reads the admin shape — the same rows plus the author. It is
  /// only ever true for the app admin with admin mode on, and the server
  /// refuses it to anyone else.
  Future<List<Suggestion>> fetchActive({
    SuggestionSort sort = SuggestionSort.likes,
    int limit = 30,
    int offset = 0,
    bool asAdmin = false,
  }) async => _rows(
    await _rpc(asAdmin ? 'admin_list_suggestions' : 'list_suggestions', {
      // Both reads order the active list the same way, so the sort chips mean
      // the same thing whichever shape the caller gets. Until 2026-12-17 the
      // admin read was sent no sort at all *and* had none — so on an app
      // admin's board the chips did nothing, and the «الأكثر طلباً» first-place
      // ribbon sat on whatever card was newest.
      'p_sort': sort.wire,
      'p_scope': 'active',
      'p_limit': limit,
      'p_offset': offset,
    }),
  );

  /// One page of «تم تنفيذها», newest completion first.
  ///
  /// The order is completion, not likes, so the sort is not a choice here — but
  /// it is still sent, so both reads are called the same way and neither relies
  /// on a server-side default.
  Future<List<Suggestion>> fetchDone({
    int limit = 30,
    int offset = 0,
    bool asAdmin = false,
  }) async => _rows(
    await _rpc(asAdmin ? 'admin_list_suggestions' : 'list_suggestions', {
      'p_sort': SuggestionSort.likes.wire,
      'p_scope': 'done',
      'p_limit': limit,
      'p_offset': offset,
    }),
  );

  /// Answers a suggestion, in public, in the app admin's own words.
  ///
  /// The reply is part of the card for **everyone** — it is the only way the
  /// board talks back — and an empty or over-long reply is refused by name.
  Future<Suggestion> reply(String id, String text) async => _one(
    await _rpc('admin_reply_suggestion', <String, Object?>{
      'p_suggestion': id,
      'p_reply': text,
    }),
  );

  /// The three headline numbers.
  Future<SuggestionStats> fetchStats() async {
    final data = await _rpc('get_suggestion_stats', const <String, Object?>{});
    if (data is Map<String, Object?>) return SuggestionStats.fromJson(data);
    return SuggestionStats.empty;
  }

  /// Posts a suggestion for the signed-in member. The server stores no sender
  /// with it.
  Future<Suggestion> create({
    required String title,
    required String body,
    required SuggestionCategory category,
  }) async => _one(
    await _rpc('create_suggestion', <String, Object?>{
      'p_title': title,
      'p_body': body,
      'p_category': category.wire,
    }),
  );

  /// How many things this member has not seen on the board yet.
  ///
  /// One integer: a suggestion someone else posted, a state move, or an answer
  /// from the app admin, since they last opened the board. The server owns the
  /// rule (a member's own post is not news to them, a deleted one is gone);
  /// this only carries the number to the badge.
  Future<int> unseenCount() async {
    final data = await _rpc(
      'suggestions_unseen_count',
      const <String, Object?>{},
    );
    return switch (data) {
      final int count => count,
      final num count => count.toInt(),
      _ => 0,
    };
  }

  /// Records that the member has just looked at the board.
  ///
  /// Opening the board is the act that answers the badge — the list is in front
  /// of them — so the screen calls this once and re-reads the count.
  Future<void> markSeen() async {
    await _rpc('mark_suggestions_seen', const <String, Object?>{});
  }

  /// Writes the caller's like as the **state they mean**, and returns the
  /// settled row, so the screen replaces its optimistic copy with the server's
  /// own count.
  ///
  /// Deliberately not a flip. A flip is destructive whenever the card's view of
  /// the world is stale, and that is not hypothetical: on 2026-12-17 a read
  /// that had lost one field made every card look unliked, so a tap removed a
  /// the member had already liked **removed** it — the heart went out and the
  /// number fell. Saying «I like this» twice changes nothing and pays nothing
  /// twice, so a stale tap can no longer invert itself, and the settled row
  /// corrects whatever the card was showing.
  Future<Suggestion> setLike(String id, {required bool liked}) async => _one(
    await _rpc('set_suggestion_like', <String, Object?>{
      'p_suggestion': id,
      'p_liked': liked,
    }),
  );

  /// Moves a suggestion to a new state (the app admin only).
  Future<Suggestion> setStatus(String id, SuggestionStatus status) async =>
      _one(
        await _rpc('admin_set_suggestion_status', <String, Object?>{
          'p_suggestion': id,
          'p_status': status.wire,
        }),
      );

  /// Soft-deletes a suggestion (the app admin only), keeping it for the undo.
  Future<Suggestion> delete(String id) async => _one(
    await _rpc('admin_delete_suggestion', <String, Object?>{
      'p_suggestion': id,
    }),
  );

  /// Brings a deleted suggestion back with its state and its likes.
  Future<Suggestion> restore(String id) async => _one(
    await _rpc('admin_restore_suggestion', <String, Object?>{
      'p_suggestion': id,
    }),
  );

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc(function, params: params);
    } on PostgrestException catch (error) {
      throw SuggestionException(_mapError(error.message));
    }
  }

  /// The server's own names, in the order they are worth checking.
  static const List<(String, SuggestionError)> _codes =
      <(String, SuggestionError)>[
        ('not_authenticated', SuggestionError.notSignedIn),
        ('forbidden', SuggestionError.notAppAdmin),
        ('title_too_short', SuggestionError.titleTooShort),
        ('title_too_long', SuggestionError.titleTooLong),
        ('body_too_long', SuggestionError.textTooLong),
        ('invalid_category', SuggestionError.invalidCategory),
        ('rate_limited', SuggestionError.rateLimited),
        ('suggestion_not_found', SuggestionError.notFound),
      ];

  static SuggestionError _mapError(String message) {
    for (final (needle, error) in _codes) {
      if (message.contains(needle)) return error;
    }
    return SuggestionError.unknown;
  }

  /// A `jsonb` array of rows. PostgREST hands it back already decoded; the
  /// string branch keeps an older gateway honest.
  static List<Suggestion> _rows(Object? data) {
    final list = switch (data) {
      final List<dynamic> rows => rows,
      final String raw => jsonDecode(raw) as List<dynamic>,
      _ => const <dynamic>[],
    };
    return <Suggestion>[
      for (final row in list) Suggestion.fromJson(row! as Map<String, Object?>),
    ];
  }

  /// A single `jsonb` row.
  static Suggestion _one(Object? data) {
    final map = switch (data) {
      final Map<String, Object?> row => row,
      final String raw => jsonDecode(raw) as Map<String, Object?>,
      _ => throw const SuggestionException(SuggestionError.unknown),
    };
    return Suggestion.fromJson(map);
  }
}
