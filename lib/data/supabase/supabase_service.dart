import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';

/// The single Supabase entry point.
///
/// Only the DATA layer may use this client. UI and logic layers must go through
/// repositories so a whole screen can be replaced without touching the backend
/// (tasks Phase 0 exit criteria).
class SupabaseService {
  SupabaseService._();

  static Future<void> initialize() async {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  static SupabaseClient get client => Supabase.instance.client;
}
