import 'package:khatwa/data/repositories/auth_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

part 'auth_provider.g.dart';

/// The auth repository (Google sign-in only — PRD §5.1).
@riverpod
AuthRepository authRepository(Ref ref) => AuthRepository();

/// Reactive auth state (sign-in / sign-out / refresh).
@riverpod
Stream<AuthState> authStateChanges(Ref ref) =>
    ref.watch(authRepositoryProvider).authStateChanges;

/// The signed-in Supabase user, or null.
///
/// Exposes a Supabase type; widgets should watch [accountUserProvider] instead
/// so the UI never depends on the backend.
@riverpod
User? currentUser(Ref ref) =>
    ref.watch(authStateChangesProvider).value?.session?.user;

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
