/// The caller's own sanction state, as `my_sanction_state` returns it.
///
/// One tiny read, used by the app to explain a blocked action kindly. It is
/// the member's own fact only — no name, no photo, no identifier beyond the
/// suspension's window and the admin's reason — so it is nothing another
/// member could ever be shown.
class MySanctionState {
  /// Creates a state.
  const MySanctionState({
    required this.suspended,
    this.endsAt,
    this.reason,
    this.serverNow,
  });

  /// Decodes the RPC's jsonb.
  factory MySanctionState.fromJson(Map<String, Object?> json) =>
      MySanctionState(
        suspended: json['suspended'] == true,
        endsAt: DateTime.tryParse('${json['ends_at']}'),
        reason: (json['reason'] as String?)?.trim(),
        serverNow: DateTime.tryParse('${json['server_now']}'),
      );

  /// A state that never suspends — the fallback when the read has not landed.
  static const MySanctionState none = MySanctionState(suspended: false);

  /// Whether an app-wide suspension is in force right now.
  final bool suspended;

  /// When it lapses, if it will (a suspension recorded before the presets
  /// existed may be indefinite).
  final DateTime? endsAt;

  /// The reason the app admin recorded.
  final String? reason;

  /// The server's own clock at the moment of the read.
  final DateTime? serverNow;

  /// The clock a countdown must be measured against. The server sends one; the
  /// device is only a last resort, and never the authority.
  DateTime get clock => serverNow ?? DateTime.now().toUtc();
}
