import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';

/// Reads/writes the `profiles` table. Tables are created in Phase 1.1.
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

  /// Updates the editable display name.
  Future<void> updateDisplayName(String userId, String displayName) async {
    await SupabaseService.client
        .from('profiles')
        .update({'display_name': displayName})
        .eq('id', userId);
  }
}
