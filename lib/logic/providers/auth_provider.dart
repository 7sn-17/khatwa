import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../data/repositories/auth_repository.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(),
);

/// Reactive auth state (sign-in / sign-out / refresh).
final authStateChangesProvider = StreamProvider<AuthState>(
  (ref) => ref.watch(authRepositoryProvider).authStateChanges,
);

/// The signed-in Supabase user, or null. Prefer [authStateChangesProvider] when
/// you need rebuilds on auth changes.
final currentUserProvider = Provider<User?>(
  (ref) => ref.watch(authRepositoryProvider).currentUser,
);
