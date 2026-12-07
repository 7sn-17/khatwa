import 'package:flutter_riverpod/flutter_riverpod.dart';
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
