import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// Reads/writes the `profiles` table (PRD §14.1).
class ProfileRepository {
  // Explicit columns only — no `SELECT *` (PRD §3.2).
  static const _columns = 'id, display_name, avatar_url, total_points_lifetime';

  /// Every member carrying verification badges, keyed by member id.
  ///
  /// The server resolves the effective set (gold owner, manual gray/blue, and
  /// automatic blue for the all-time leader) and returns only ids and tiers.
  /// A member may have more than one badge (for example gold plus blue).
  Future<Map<String, List<VerificationBadgeTier>>>
  fetchVerificationBadges() async {
    final data = await SupabaseService.client.rpc<Object?>('verified_badges');
    if (data is! List) return const <String, List<VerificationBadgeTier>>{};
    final result = <String, List<VerificationBadgeTier>>{};
    for (final row in data) {
      if (row is! Map) continue;
      final id = row['user_id'];
      final tier = VerificationBadgeTier.tryParse(row['badge']);
      if (id is String && tier != null) {
        final list = result.putIfAbsent(id, () => <VerificationBadgeTier>[]);
        if (!list.contains(tier)) list.add(tier);
      }
    }
    for (final list in result.values) {
      list.sort((a, b) => a.index.compareTo(b.index));
    }
    return result;
  }

  /// The live copy and automatic-blue switch for the verification badges.
  Future<VerificationBadgeConfig?> fetchVerificationBadgeConfig() async {
    final data = await SupabaseService.client.rpc<Object?>(
      'get_verification_badge_config',
    );
    if (data is! List || data.isEmpty) return null;
    final row = data.first;
    if (row is! Map) return null;
    return VerificationBadgeConfig.fromJson(Map<String, Object?>.from(row));
  }

  /// Loads a profile by id, or null if it does not exist.
  Future<Profile?> fetchProfile(String userId) async {
    final data = await SupabaseService.client
        .from('profiles')
        .select(_columns)
        .eq('id', userId)
        .maybeSingle();
    if (data == null) return null;
    return Profile.fromJson(data);
  }

  /// Creates the profile from the Google identity when the
  /// `on_auth_user_created` trigger has not — the safety net. It is only called
  /// when [fetchProfile] returned null, so the merge is an insert; the client
  /// holds `UPDATE` on the two editable columns only, never on `id`.
  Future<Profile> upsertProfile({
    required String id,
    required String displayName,
    String? avatarUrl,
  }) async {
    final data = await SupabaseService.client
        .from('profiles')
        .upsert({
          'id': id,
          'display_name': displayName,
          'avatar_url': avatarUrl,
        })
        .select(_columns)
        .single();
    return Profile.fromJson(data);
  }

  /// Saves the editable display name and returns the stored row.
  Future<Profile> updateDisplayName(String userId, String displayName) async {
    final data = await SupabaseService.client
        .from('profiles')
        .update({'display_name': displayName})
        .eq('id', userId)
        .select(_columns)
        .single();
    return Profile.fromJson(data);
  }

  /// Saves the avatar URL (null clears it) and returns the stored row.
  ///
  /// The client only holds `UPDATE` on `display_name` and `avatar_url`
  /// (migration phase 1.7), so this cannot touch anything else.
  Future<Profile> updateAvatar(String userId, String? avatarUrl) async {
    final data = await SupabaseService.client
        .from('profiles')
        .update({'avatar_url': avatarUrl})
        .eq('id', userId)
        .select(_columns)
        .single();
    return Profile.fromJson(data);
  }
}
