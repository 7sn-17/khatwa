import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/profile.dart';
import '../../data/repositories/profile_repository.dart';

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(),
);

/// Loads a profile by user id. Requires the `profiles` table (Phase 1.1).
final profileProvider = FutureProvider.family<Profile?, String>(
  (ref, userId) => ref.watch(profileRepositoryProvider).fetchProfile(userId),
);
