/// The server-side verification tiers shown beside a member's name.
///
/// Gold is the app owner only (`profiles.is_verified_owner`); gray and blue
/// are assigned manually from the app-admin dashboard, and blue is also
/// granted automatically to the all-time points leader. A member can carry
/// more than one effective badge. The server resolves the set and never lets
/// the client decide a tier.
enum VerificationBadgeTier {
  /// The app owner.
  gold('gold'),

  /// Admin / moderator.
  gray('gray'),

  /// Trusted user / supporter, and the automatic all-time leader badge.
  blue('blue');

  VerificationBadgeTier(this.wire);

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

/// The live, app-admin-editable copy and automatic-blue switch for the
/// verification badges (`get_verification_badge_config`).
class VerificationBadgeConfig {
  /// Creates the config row.
  const VerificationBadgeConfig({
    required this.autoBlueEnabled,
    required this.goldName,
    required this.goldDescription,
    required this.grayName,
    required this.grayDescription,
    required this.blueName,
    required this.blueDescription,
    this.updatedAt,
  });

  /// Decodes one `get_verification_badge_config` row.
  factory VerificationBadgeConfig.fromJson(Map<String, Object?> json) =>
      VerificationBadgeConfig(
        autoBlueEnabled: json['auto_blue_enabled'] == true,
        goldName: (json['gold_name'] as String?) ?? '',
        goldDescription: (json['gold_description'] as String?) ?? '',
        grayName: (json['gray_name'] as String?) ?? '',
        grayDescription: (json['gray_description'] as String?) ?? '',
        blueName: (json['blue_name'] as String?) ?? '',
        blueDescription: (json['blue_description'] as String?) ?? '',
        updatedAt: DateTime.tryParse('${json['updated_at'] ?? ''}'),
      );

  /// Whether the blue badge automatically follows the all-time leader.
  final bool autoBlueEnabled;

  /// The gold badge's display name.
  final String goldName;

  /// The gold badge's explanation.
  final String goldDescription;

  /// The gray badge's display name.
  final String grayName;

  /// The gray badge's explanation.
  final String grayDescription;

  /// The blue badge's display name.
  final String blueName;

  /// The blue badge's explanation.
  final String blueDescription;

  /// When an app admin last changed the config.
  final DateTime? updatedAt;

  /// The display name for [tier], or an empty string when missing.
  String nameFor(VerificationBadgeTier tier) => switch (tier) {
    VerificationBadgeTier.gold => goldName,
    VerificationBadgeTier.gray => grayName,
    VerificationBadgeTier.blue => blueName,
  };

  /// The explanation for [tier], or an empty string when missing.
  String descriptionFor(VerificationBadgeTier tier) => switch (tier) {
    VerificationBadgeTier.gold => goldDescription,
    VerificationBadgeTier.gray => grayDescription,
    VerificationBadgeTier.blue => blueDescription,
  };

  /// Returns a copy with the selected fields replaced.
  VerificationBadgeConfig copyWith({
    bool? autoBlueEnabled,
    String? goldName,
    String? goldDescription,
    String? grayName,
    String? grayDescription,
    String? blueName,
    String? blueDescription,
    DateTime? updatedAt,
  }) => VerificationBadgeConfig(
    autoBlueEnabled: autoBlueEnabled ?? this.autoBlueEnabled,
    goldName: goldName ?? this.goldName,
    goldDescription: goldDescription ?? this.goldDescription,
    grayName: grayName ?? this.grayName,
    grayDescription: grayDescription ?? this.grayDescription,
    blueName: blueName ?? this.blueName,
    blueDescription: blueDescription ?? this.blueDescription,
    updatedAt: updatedAt ?? this.updatedAt,
  );
}
