import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Reads client configuration from `.env`.
///
/// Only non-secret, client-safe values live here. The Supabase publishable
/// (anon) key and Firebase config are shipped inside the app by design; the
/// Supabase service_role key and Firebase service-account keys must NEVER be
/// placed here (PRD §3.2, tasks Phase 0).
class AppConfig {
  AppConfig._();

  static bool _initialized = false;

  static void initialize() => _initialized = true;

  static String get supabaseUrl => _read('SUPABASE_URL');

  static String get supabaseAnonKey => _read('SUPABASE_ANON_KEY');

  static String get googleOAuthRedirect => _read(
    'GOOGLE_OAUTH_REDIRECT',
    fallback: 'com.hasan.khatwa://login-callback',
  );

  // Firebase client config. Kept in `.env` (gitignored) so no keys live in the
  // repository, per the confidentiality policy in AGENTS.md.
  static String get firebaseApiKey => _read('FIREBASE_API_KEY');
  static String get firebaseAppId => _read('FIREBASE_APP_ID');
  static String get firebaseMessagingSenderId =>
      _read('FIREBASE_MESSAGING_SENDER_ID');
  static String get firebaseProjectId => _read('FIREBASE_PROJECT_ID');
  static String get firebaseStorageBucket => _read('FIREBASE_STORAGE_BUCKET');

  static String _read(String key, {String fallback = ''}) {
    assert(_initialized, 'Call AppConfig.initialize() after dotenv.load().');
    final value = dotenv.maybeGet(key);
    if (value == null || value.isEmpty) return fallback;
    return value;
  }
}
