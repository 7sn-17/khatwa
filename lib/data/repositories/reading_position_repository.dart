import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// One reading position as the **account** holds it.
class AccountReadingPosition {
  /// Creates an account position.
  const AccountReadingPosition({
    required this.page,
    required this.updatedAt,
    this.scope,
  });

  /// Decodes a `reading_positions` row (or the answer of a write).
  static AccountReadingPosition? fromRow(Object? data) {
    final row = data is List ? (data.isEmpty ? null : data.first) : data;
    if (row is! Map<String, Object?>) return null;
    final page = (row['page'] as num?)?.toInt();
    final at = row['updated_at'];
    if (page == null || at is! String) return null;
    final scope = row['scope'];
    return AccountReadingPosition(
      page: page,
      updatedAt: DateTime.parse(at),
      scope: scope is String && scope.isNotEmpty ? scope : null,
    );
  }

  /// The page the member was on.
  final int page;

  /// When their device turned to it.
  final DateTime updatedAt;

  /// The reading context of the counted page: assignment id or `free`.
  ///
  /// Null on legacy rows written before counted-reading separation; those are
  /// treated as unproven browsing, never as a computed read position.
  final String? scope;
}

/// The member's own reading position: one page per account, for every way into
/// the reader (owner, 2026-12-13).
///
/// `reading_positions` is private — RLS on and no grant to `authenticated` — so
/// these two RPCs are the only way in, and both are the **caller's own** row:
/// there is no parameter that could name another account, so one member's page
/// can never be read by another (the profile row is readable by group-mates,
/// and a reading position is nobody else's business — which is why it does not
/// live there).
///
/// Everything here is best effort by design: a navigation is never held up by a
/// request, and a failure leaves the value on the device, marked pending, for
/// the next navigation or the next session.
class ReadingPositionRepository {
  /// The account's saved position, or null when nothing was saved yet.
  ///
  /// Null is the honest answer for a member who has never turned a page: the
  /// reader then opens on the default the caller gave it, and the position
  /// starts being saved from the first navigation.
  Future<AccountReadingPosition?> fetch() async =>
      AccountReadingPosition.fromRow(
        await _rpc('my_reading_position', const <String, Object?>{}),
      );

  /// Saves one navigation, and answers the position the **account** now holds.
  ///
  /// That is this page unless something newer was already stored — another
  /// device, or an earlier navigation on this one — in which case the answer is
  /// the row that won, and the caller adopts it. The server owns that rule (the
  /// claimed moment can never be older than what is kept, and never in the
  /// future), so a late, replayed or offline write can never move the position
  /// backwards.
  Future<AccountReadingPosition?> save({
    required int page,
    required DateTime at,
    String? scope,
    String? idempotencyKey,
  }) async {
    return AccountReadingPosition.fromRow(
      await _rpc('set_reading_position', <String, Object?>{
        'p_page': page,
        'p_updated_at': at.toUtc().toIso8601String(),
        if (scope != null) 'p_scope': scope,
      }),
    );
  }

  Future<Object?> _rpc(String function, Map<String, Object?> params) async {
    try {
      return await SupabaseService.client.rpc<Object?>(
        function,
        params: params,
      );
    } on TimeoutException {
      throw const ReadingPositionException(offline: true);
    } on SocketException {
      throw const ReadingPositionException(offline: true);
    } on http.ClientException {
      // A dropped connection or a truncated response: the device never got an
      // answer.
      throw const ReadingPositionException(offline: true);
    } on PostgrestException {
      // A server answer. The position is silent either way — the caller keeps
      // the value and tries again — so the only thing that matters here is that
      // it is not the device's connection at fault.
      throw const ReadingPositionException(offline: false);
    }
  }
}

/// Whether the account's position should replace the one on this device.
///
/// The later moment wins. An **undated** local value (the mushaf's old
/// device-only note, or a backup restored onto a new phone) always yields: a
/// page that never left the device cannot claim to be newer than one that did,
/// and that is what keeps a fresh install from overwriting a real position. A
/// tie also goes to the account, so replaying the same navigation cannot flip
/// the page.
bool readingPositionTakesAccount({
  required DateTime? localAt,
  required DateTime? accountAt,
}) {
  if (accountAt == null) return false;
  if (localAt == null) return true;
  return accountAt.isAfter(localAt);
}

/// Wraps the two RPCs' transport failures so the caller can tell "not now" from
/// "no": both are handled the same way (keep the value and try later), and
/// neither is ever shown to the member — a reading position is silent.
class ReadingPositionException implements Exception {
  /// Creates a [ReadingPositionException] for [offline].
  const ReadingPositionException({required this.offline});

  /// Whether nothing was reachable at all (no connection, a timeout, a dropped
  /// socket) as opposed to a server answer.
  final bool offline;

  @override
  String toString() => 'ReadingPositionException(offline: $offline)';
}
