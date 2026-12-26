import 'package:khatwa/data/repositories/auth_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'auth_provider.g.dart';

// The three primitives below are kept alive for the **session**: the router
// rebuilds the whole app on a sign-in or a sign-out, and the long-lived
// providers that must follow the account (the reading position, which is held
// against the signed-in member and must reload on a switch) can only depend on
// other `keepAlive` providers. Each of these is a stream subscription or a pure
// read, so keeping it costs nothing the app does not already hold — the
// router's own listener was already alive for the whole session.
//
// The views built on top (`session`, `accountUser`) stay auto-dispose: they are
// per-screen reads and may watch a `keepAlive` provider freely.

/// The auth repository (Google sign-in only — PRD §5.1).
@Riverpod(keepAlive: true)
AuthRepository authRepository(Ref ref) => AuthRepository();

/// Reactive auth state (sign-in / sign-out / refresh).
@Riverpod(keepAlive: true)
Stream<AuthState> authStateChanges(Ref ref) =>
    ref.watch(authRepositoryProvider).authStateChanges;

/// The session this process is holding right now, read **synchronously**.
///
/// [authStateChanges] is a stream, so its value is null until the first event
/// arrives — a frame or more after the first build. The router cannot wait a
/// frame, because that wait is exactly the flash its redirect exists to
/// prevent; and `Supabase.initialize()` restores the stored session before the
/// app is ever built, so the client already knows the answer.
///
/// Watching the stream is what keeps this live: it is re-read on every auth
/// event, so the router sees a sign-out (and a sign-in) the moment it happens.
/// Exposes a Supabase type; widgets should watch [accountUserProvider] instead.
@riverpod
Session? session(Ref ref) {
  ref.watch(authStateChangesProvider);
  return ref.watch(authRepositoryProvider).currentSession;
}

/// The signed-in Supabase user, or null.
///
/// Exposes a Supabase type; widgets should watch [accountUserProvider] instead
/// so the UI never depends on the backend. Kept alive so a long-lived provider
/// (the reading position) can follow an account switch.
@Riverpod(keepAlive: true)
User? currentUser(Ref ref) {
  // Keep watching the stream for sign-in/sign-out, but answer synchronously
  // from the restored session on the very first build (the same rule as
  // `session`): a reader opened before the stream's first event must already
  // know whose reading position it is saving.
  ref.watch(authStateChangesProvider);
  try {
    return ref.watch(authRepositoryProvider).currentSession?.user;
  } on Object {
    // Widget tests and pre-bootstrap paths have no Supabase instance: treat
    // them as signed out instead of failing the whole provider graph.
    return null;
  }
}

/// What the app needs about the signed-in user, with no Supabase type leaking
/// into the UI: id, Google name, Google picture URL and the account email.
typedef AccountUser = ({
  String id,
  String name,
  String? avatarUrl,
  String? email,
});

/// The signed-in user reduced to plain values (Google name + picture).
@riverpod
AccountUser? accountUser(Ref ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return null;

  final metadata = user.userMetadata ?? <String, dynamic>{};
  final name =
      (metadata['full_name'] ??
              metadata['name'] ??
              user.email?.split('@').first ??
              '')
          .toString();
  final avatarUrl = (metadata['avatar_url'] ?? metadata['picture'])?.toString();
  return (id: user.id, name: name, avatarUrl: avatarUrl, email: user.email);
}
