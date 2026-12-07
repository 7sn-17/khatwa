import 'package:khatwa/core/config/app_config.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// The single Supabase entry point.
///
/// Only the DATA layer may use this client. UI and logic layers must go through
/// repositories so the UI can be replaced without touching the backend.
class SupabaseService {
  SupabaseService._();

  static bool _initialized = false;

  /// Whether [initialize] has completed successfully.
  static bool get isInitialized => _initialized;

  /// Initializes the Supabase client from `.env`.
  ///
  /// Idempotent: safe to call again on a retry. Throws a readable error when
  /// the configuration is missing, so the startup error screen can show it.
  static Future<void> initialize() async {
    if (_initialized) return;

    final url = AppConfig.supabaseUrl;
    final key = AppConfig.supabaseAnonKey;
    if (url.isEmpty || key.isEmpty) {
      throw StateError(
        'SUPABASE_URL / SUPABASE_ANON_KEY are missing from .env.',
      );
    }

    await Supabase.initialize(url: url, publishableKey: key);
    _initialized = true;
  }

  /// The shared, already-initialized client.
  static SupabaseClient get client => Supabase.instance.client;
}
