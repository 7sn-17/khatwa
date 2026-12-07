import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// Reads/writes the `profiles` table (PRD §14.1).
class ProfileRepository {
  // Explicit columns only — no `SELECT *` (PRD §3.2).
  static const _columns = 'id, display_name, avatar_url, total_points_lifetime';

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

  /// Creates the profile from the Google identity, or refreshes its stored
  /// name/picture when it already exists. Safety net for the database trigger
  /// that seeds `profiles` on first sign-in.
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
}
