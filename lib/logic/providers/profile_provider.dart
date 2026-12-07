import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_provider.g.dart';

/// The profile repository.
@riverpod
ProfileRepository profileRepository(Ref ref) => ProfileRepository();

/// Loads a profile by user id (requires the `profiles` table, Phase 1.1).
@riverpod
Future<Profile?> profile(Ref ref, String userId) =>
    ref.watch(profileRepositoryProvider).fetchProfile(userId);
