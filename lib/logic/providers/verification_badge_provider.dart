import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:khatwa/data/models/verification_badge.dart';
import 'package:khatwa/logic/providers/profile_provider.dart';

/// Every member carrying verification badges, keyed by member id.
///
/// One small server read (`verified_badges()`) shared by every badge on screen.
/// Kept alive for the session; the app-admin write invalidates it so a newly
/// assigned gray/blue badge or a changed leader appears everywhere at once.
final verificationBadgesProvider =
    FutureProvider<Map<String, List<VerificationBadgeTier>>>(
      (ref) => ref.watch(profileRepositoryProvider).fetchVerificationBadges(),
    );

/// The live badge names/descriptions and automatic-blue switch.
///
/// Read by the app-admin badges section; the badge explanation sheet reads the
/// same server config on each open so changes reach every member without an app
/// update.
final verificationBadgeConfigProvider =
    FutureProvider<VerificationBadgeConfig?>(
      (ref) =>
          ref.watch(profileRepositoryProvider).fetchVerificationBadgeConfig(),
    );
