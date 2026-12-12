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
/// No read returns a sender: the shape has none. That is why there is no author
/// lookup, no avatar fetch and no join anywhere here — the feature costs fewer
/// queries *because* it has no identity.
class SuggestionsRepository {
  /// One page of the active list, in the requested order.
  Future<List<Suggestion>> fetchActive({
    SuggestionSort sort = SuggestionSort.likes,
    int limit = 30,
    int offset = 0,
  }) async => _rows(
    await _rpc('list_suggestions', <String, Object?>{
      'p_sort': sort.wire,
      'p_scope': 'active',
      'p_limit': limit,
      'p_offset': offset,
    }),
  );

  /// One page of «تم تنفيذها», newest completion first.
  Future<List<Suggestion>> fetchDone({int limit = 30, int offset = 0}) async =>
      _rows(
        await _rpc('list_suggestions', <String, Object?>{
          'p_sort': 'likes',
          'p_scope': 'done',
          'p_limit': limit,
          'p_offset': offset,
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

  /// Adds or removes the caller's like and returns the settled row, so the
  /// screen replaces its optimistic copy with the server's own count.
  Future<Suggestion> toggleLike(String id) async => _one(
    await _rpc('toggle_suggestion_like', <String, Object?>{'p_suggestion': id}),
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
