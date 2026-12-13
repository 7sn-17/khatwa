/// The caller's own invitation facts — one `my_referral_stats` row.
///
/// The code is the member's to share, `joined` is how many friends used it, and
/// `confirmed` is how many of them became **readers** (finished their first
/// wird) — which is the number the invitations board ranks, because that is the
/// one a farm of empty accounts cannot inflate.
class ReferralStats {
  /// Creates the caller's invitation facts.
  const ReferralStats({
    required this.code,
    required this.joined,
    required this.confirmed,
    required this.pointsEach,
    this.hasRedeemed = false,
  });

  /// Decodes a `my_referral_stats` row. Missing keys, or no row at all, answer
  /// with an empty code rather than failing the screen.
  factory ReferralStats.fromJson(Map<String, Object?> json) => ReferralStats(
    code: (json['code'] as String?) ?? '',
    joined: (json['joined'] as num?)?.toInt() ?? 0,
    confirmed: (json['confirmed'] as num?)?.toInt() ?? 0,
    pointsEach: (json['points_each'] as num?)?.toInt() ?? 0,
    hasRedeemed: (json['has_redeemed'] as bool?) ?? false,
  );

  /// Nothing known yet: no code to show, so nothing is shared either.
  static const ReferralStats empty = ReferralStats(
    code: '',
    joined: 0,
    confirmed: 0,
    pointsEach: 0,
  );

  /// The member's own invitation code, or empty before the first read.
  final String code;

  /// Friends who used the code (including the ones who have not read yet).
  final int joined;

  /// Of those, the ones who finished their first wird.
  final int confirmed;

  /// What one invitation pays each side (the server's own number).
  final int pointsEach;

  /// Whether the member has already redeemed **someone else's** code.
  ///
  /// The server's own fact (`profiles.has_redeemed_invite`, set in the same
  /// transaction as the link), never something the app infers. It is what turns
  /// the Settings gift into a checkmark — and a member may redeem once, ever.
  final bool hasRedeemed;

  /// Whether there is a code to share. Sharing waits for this, so a broken
  /// invitation can never leave the app.
  bool get hasCode => code.isNotEmpty;

  /// Whether any friend has joined with the code.
  bool get hasInvitees => joined > 0;

  /// Whether some of them are still only joined, not reading — the difference
  /// the profile card explains in one line.
  bool get hasPendingInvitees => joined > confirmed;
}
