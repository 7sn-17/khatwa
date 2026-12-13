import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:khatwa/data/models/referral_stats.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Why entering an invitation code was refused.
///
/// The server owns every rule and answers with a named refusal; this is only
/// the name the UI needs to say one clean sentence in the sheet it came from.
enum ReferralError {
  /// No such code (also an empty or malformed one).
  invalidCode,

  /// That is the member's own code.
  ownCode,

  /// The member has already used someone's code — a member is referred once.
  alreadyReferred,

  /// The device could not reach the server at all, so the code is kept and
  /// tried again rather than refused.
  offline,

  /// Anything else.
  unknown,
}

/// Thrown by [ReferralRepository]; the UI maps [error] to a message.
class ReferralException implements Exception {
  /// Creates a refusal.
  const ReferralException(this.error);

  /// Why it was refused.
  final ReferralError error;

  @override
  String toString() => 'ReferralException($error)';
}

/// What a successful code entry answered.
typedef EnteredReferral = ({String inviterName, int points});

/// Referrals: the member's own code, and entering a friend's (owner,
/// 2026-12-13).
///
/// `referrals` is private — RLS on and revoked from both client roles — so the
/// two RPCs are the only way in. Neither takes a user id: one answers the
/// caller's own facts, the other links the caller, so there is no parameter
/// that could name another account.
///
/// The +5/+5 and the two notifications are the linking RPC's own work, inside
/// one transaction, so nothing here has to remember to be atomic.
class ReferralRepository {
  /// The caller's code, how many friends joined, and what each pays.
  Future<ReferralStats> fetchStats() async {
    try {
      final data = await SupabaseService.client.rpc<Object?>(
        'my_referral_stats',
      );
      final row = data is List ? (data.isEmpty ? null : data.first) : data;
      if (row is! Map<String, Object?>) return ReferralStats.empty;
      return ReferralStats.fromJson(row);
    } on PostgrestException {
      throw const ReferralException(ReferralError.unknown);
    } on TimeoutException {
      throw const ReferralException(ReferralError.offline);
    } on SocketException {
      throw const ReferralException(ReferralError.offline);
    } on http.ClientException {
      throw const ReferralException(ReferralError.offline);
    }
  }

  /// Enters a friend's code. The code is normalised here as well as on the
  /// server, so the field, the request and the row all hold the same string.
  Future<EnteredReferral> enterCode(String rawCode) async {
    final code = rawCode.trim().toUpperCase();
    try {
      final data = await SupabaseService.client.rpc<Object?>(
        'enter_referral_code',
        params: <String, Object?>{'p_code': code},
      );
      final row = data is List ? (data.isEmpty ? null : data.first) : data;
      final map = row is Map<String, Object?> ? row : const <String, Object?>{};
      return (
        inviterName: (map['inviter_name'] as String?) ?? '',
        points: (map['points'] as num?)?.toInt() ?? 0,
      );
    } on PostgrestException catch (error) {
      throw ReferralException(_mapError(error.message));
    } on TimeoutException {
      throw const ReferralException(ReferralError.offline);
    } on SocketException {
      throw const ReferralException(ReferralError.offline);
    } on http.ClientException {
      throw const ReferralException(ReferralError.offline);
    }
  }

  static ReferralError _mapError(String message) {
    if (message.contains('invalid_code')) return ReferralError.invalidCode;
    if (message.contains('own_code')) return ReferralError.ownCode;
    if (message.contains('already_referred')) {
      return ReferralError.alreadyReferred;
    }
    return ReferralError.unknown;
  }
}
