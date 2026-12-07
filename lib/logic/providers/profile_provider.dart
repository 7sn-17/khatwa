import 'package:khatwa/data/models/profile.dart';
import 'package:khatwa/data/repositories/profile_repository.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_provider.g.dart';

/// The profile repository.
@riverpod
ProfileRepository profileRepository(Ref ref) => ProfileRepository();

/// Loads any profile by id (e.g. a group member's name and picture).
///
/// RLS limits this to your own profile and the profiles of people who share a
/// group with you.
@riverpod
Future<Profile?> profile(Ref ref, String userId) =>
    ref.watch(profileRepositoryProvider).fetchProfile(userId);
