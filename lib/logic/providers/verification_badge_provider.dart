import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';

/// Every member carrying a verification badge, keyed by member id.
///
/// One small server read (`verified_badges()`) shared by every badge on screen.
/// Kept alive for the session; the app-admin write invalidates it so a newly
/// assigned gray/blue badge appears everywhere at once.
final verificationBadgesProvider =
    FutureProvider<Map<String, VerificationBadgeTier>>((ref) async {
      return ref.watch(profileRepositoryProvider).fetchVerificationBadges();
    });
