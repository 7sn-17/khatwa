import 'package:flutter_dotenv/flutter_dotenv.dart';

/// Reads client configuration from the gitignored `.env` (see `.env.example`).
///
/// Only non-secret, client-safe values live here. Never place the Supabase
/// `service_role` key or a Firebase service-account key in `.env` for the app.
class AppConfig {
  AppConfig._();

  static bool _initialized = false;

  /// Enables reads; call after `dotenv.load`.
  static void initialize() => _initialized = true;

  /// Supabase project URL.
  static String get supabaseUrl => _read('SUPABASE_URL');

  /// Supabase publishable (anon) key — client-safe.
  static String get supabaseAnonKey => _read('SUPABASE_ANON_KEY');

  /// OAuth deep-link redirect for the Android app.
  static String get googleOAuthRedirect => _read(
    'GOOGLE_OAUTH_REDIRECT',
    fallback: 'com.hasan.khatwa://login-callback',
  );

  /// Google OAuth **Web** client ID (the same value set in the Supabase Google
  /// provider). Used as `serverClientId` for native Google Sign-In, so the ID
  /// token it returns is accepted by Supabase. Not a secret.
  static String get googleWebClientId => _read('GOOGLE_WEB_CLIENT_ID');

  /// Firebase API key (client-safe; restricted by package + SHA).
  static String get firebaseApiKey => _read('FIREBASE_API_KEY');

  /// Firebase Android app id.
  static String get firebaseAppId => _read('FIREBASE_APP_ID');

  /// Firebase messaging sender id.
  static String get firebaseMessagingSenderId =>
      _read('FIREBASE_MESSAGING_SENDER_ID');

  /// Firebase project id.
  static String get firebaseProjectId => _read('FIREBASE_PROJECT_ID');

  /// Firebase storage bucket.
  static String get firebaseStorageBucket => _read('FIREBASE_STORAGE_BUCKET');

  static String _read(String key, {String fallback = ''}) {
    // Configuration is optional: a build that never loaded `.env` (tests, a
    // misconfigured build) reads the fallback instead of throwing, and every
    // consumer already treats an empty value as "not configured".
    if (!_initialized) return fallback;
    final value = dotenv.maybeGet(key);
    if (value == null || value.isEmpty) return fallback;
    return value;
  }
}
