import 'package:google_sign_in/google_sign_in.dart';
import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Authentication against Supabase. Google only (PRD §5.1).
///
/// Sign-in is native: `google_sign_in` shows the Google account picker in the
/// app (no browser hop) and returns an ID token that Supabase verifies with the
/// Google provider's Web client ID.
class AuthRepository {
  static bool _googleInitialized = false;

  GoTrueClient get _auth => SupabaseService.client.auth;

  /// The signed-in user, or null.
  User? get currentUser => _auth.currentUser;

  /// The active session, or null.
  Session? get currentSession => _auth.currentSession;

  /// Emits on sign-in, sign-out and token refresh.
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  /// Runs the native Google account picker and exchanges the ID token for a
  /// Supabase session.
  ///
  /// Returns `false` when the user dismisses the picker (not an error). Throws
  /// when sign-in itself fails.
  Future<bool> signInWithGoogle() async {
    await _ensureGoogleInitialized();

    final GoogleSignInAccount account;
    try {
      account = await GoogleSignIn.instance.authenticate();
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) return false;
      rethrow;
    }

    final idToken = account.authentication.idToken;
    if (idToken == null || idToken.isEmpty) {
      throw StateError('Google Sign-In returned no ID token.');
    }

    final response = await _auth.signInWithIdToken(
      provider: OAuthProvider.google,
      idToken: idToken,
    );
    return response.session != null;
  }

  /// Initializes the plugin once, with the Web client ID as `serverClientId`.
  Future<void> _ensureGoogleInitialized() async {
    if (_googleInitialized) return;
    final clientId = AppConfig.googleWebClientId;
    if (clientId.isEmpty) {
      throw StateError('GOOGLE_WEB_CLIENT_ID is not configured.');
    }
    await GoogleSignIn.instance.initialize(serverClientId: clientId);
    _googleInitialized = true;
  }

  /// Signs the current user out.
  Future<void> signOut() => _auth.signOut();

  /// Deletes the account server-side (Edge Function) and clears the session.
  /// The function transfers group admin to the oldest member first (PRD §5.3).
  Future<void> deleteAccount() async {
    await SupabaseService.client.functions.invoke('delete-account');
    await _auth.signOut();
  }
}
