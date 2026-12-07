import 'package:khatwa/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The single Supabase entry point.
///
/// Only the DATA layer may use this client. UI and logic layers must go through
/// repositories so the UI can be replaced without touching the backend.
class SupabaseService {
  SupabaseService._();

  /// Initializes the Supabase client from `.env`.
  static Future<void> initialize() async {
    await Supabase.initialize(
      url: AppConfig.supabaseUrl,
      publishableKey: AppConfig.supabaseAnonKey,
    );
  }

  /// The shared, already-initialized client.
  static SupabaseClient get client => Supabase.instance.client;
}
