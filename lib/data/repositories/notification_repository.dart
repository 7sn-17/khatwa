import 'package:khatwa/data/supabase/supabase_service.dart';

/// Registers this device for notifications through the Phase 1.5 RPCs
/// (PRD §12).
///
/// The token is the Firebase Installation id; the server stores it against the
/// signed-in user and the Edge Function sends to it. Only the DATA layer talks
/// to Supabase.
class NotificationRepository {
  /// Stores [token] as this device's registration for the caller.
  Future<void> registerDevice(String token) async {
    await SupabaseService.client.rpc<Object?>(
      'register_device',
      params: {'p_token': token, 'p_platform': 'android'},
    );
  }

  /// Removes [token] for the caller, so the account stops reaching this device.
  Future<void> unregisterDevice(String token) async {
    await SupabaseService.client.rpc<Object?>(
      'unregister_device',
      params: {'p_token': token},
    );
  }
}
