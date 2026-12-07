import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/data/supabase/supabase_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Authentication against Supabase. Google only (PRD §5.1).
class AuthRepository {
  GoTrueClient get _auth => SupabaseService.client.auth;

  /// The signed-in user, or null.
  User? get currentUser => _auth.currentUser;

  /// The active session, or null.
  Session? get currentSession => _auth.currentSession;

  /// Emits on sign-in, sign-out and token refresh.
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  /// Opens the Google consent screen and returns via the OAuth redirect.
  Future<void> signInWithGoogle() async {
    await _auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.googleOAuthRedirect,
    );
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
