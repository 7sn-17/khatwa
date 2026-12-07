import '../models/profile.dart';
import '../supabase/supabase_service.dart';

/// Reads/writes the `profiles` table. Tables are created in Phase 1.1.
class ProfileRepository {
  /// No `SELECT *` — explicit columns only (PRD §3.2).
  static const _columns = 'id, display_name, avatar_url, total_points_lifetime';

  Future<Profile?> fetchProfile(String userId) async {
    final data = await SupabaseService.client
        .from('profiles')
        .select(_columns)
        .eq('id', userId)
        .maybeSingle();
    if (data == null) return null;
    return Profile.fromMap(data);
  }

  Future<void> updateDisplayName(String userId, String displayName) async {
    await SupabaseService.client
        .from('profiles')
        .update({'display_name': displayName})
        .eq('id', userId);
  }
}
