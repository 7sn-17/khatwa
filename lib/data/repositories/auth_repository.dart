import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/app_config.dart';
import '../supabase/supabase_service.dart';

/// Authentication against Supabase. Google only (PRD §5.1).
class AuthRepository {
  GoTrueClient get _auth => SupabaseService.client.auth;

  User? get currentUser => _auth.currentUser;

  Session? get currentSession => _auth.currentSession;

  /// Emits on sign-in, sign-out and token refresh.
  Stream<AuthState> get authStateChanges => _auth.onAuthStateChange;

  /// Opens the Google consent screen and returns via [AppConfig.googleOAuthRedirect].
  Future<void> signInWithGoogle() async {
    await _auth.signInWithOAuth(
      OAuthProvider.google,
      redirectTo: AppConfig.googleOAuthRedirect,
    );
  }

  Future<void> signOut() => _auth.signOut();

  /// Account deletion is server-side (RLS + admin transfer happen in a
  /// database function/Edge Function). Implemented in Phase 1.1 — PRD §5.3.
  Future<void> deleteAccount() async {
    await SupabaseService.client.functions.invoke('delete-account');
  }
}
