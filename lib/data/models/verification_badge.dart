/// The server-side verification tiers shown beside a member's name.
///
/// Gold is the app owner only (`profiles.is_verified_owner`); gray and blue
/// are assigned manually from the app-admin dashboard. The server resolves
/// precedence (gold wins) and never lets the client decide a tier.
enum VerificationBadgeTier {
  /// The app owner.
  gold('gold'),

  /// Admin / moderator.
  gray('gray'),

  /// Trusted user / supporter.
  blue('blue');

  const VerificationBadgeTier(this.wire);

  /// The value the server sends.
  final String wire;

  /// Parses a server tier, returning null for an unknown or empty value.
  static VerificationBadgeTier? tryParse(Object? raw) {
    if (raw is! String) return null;
    for (final tier in values) {
      if (tier.wire == raw) return tier;
    }
    return null;
  }
}
