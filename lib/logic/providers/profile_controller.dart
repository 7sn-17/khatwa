import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/logic/providers/auth_provider.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_controller.g.dart';

/// The signed-in user's profile.
///
/// Loads it, seeds it from the Google identity when the database trigger has
/// not, and edits it. Widgets talk to this controller only — never to Supabase.
@riverpod
class ProfileController extends _$ProfileController {
  @override
  Future<Profile?> build() async {
    final account = ref.watch(accountUserProvider);
    if (account == null) return null;

    final repository = ref.watch(profileRepositoryProvider);
    final existing = await repository.fetchProfile(account.id);
    if (existing != null) return existing;

    return repository.upsertProfile(
      id: account.id,
      displayName: account.name,
      avatarUrl: account.avatarUrl,
    );
  }

  /// Saves a new display name (trimmed) and updates the local state.
  Future<void> rename(String rawName) async {
    final name = rawName.trim();
    final account = ref.read(accountUserProvider);
    if (account == null || name.isEmpty) return;

    final updated = await ref
        .read(profileRepositoryProvider)
        .updateDisplayName(account.id, name);
    state = AsyncData(updated);
  }

  /// Signs the user out.
  Future<void> signOut() => ref.read(authRepositoryProvider).signOut();

  /// Deletes the account server-side and clears the session (PRD §5.3).
  Future<void> deleteAccount() =>
      ref.read(authRepositoryProvider).deleteAccount();
}
