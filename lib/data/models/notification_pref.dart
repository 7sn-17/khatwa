/// One switchable notification kind and whether the member wants it (Stage C).
///
/// The five kinds the server owns — `encouragement`, `bidding`,
/// `friend_finished`, `khatmah`, `streak` — come from `my_notification_prefs`,
/// which answers with **every** kind and its effective value, so a kind the
/// member never touched arrives enabled rather than missing. The screen never
/// has to reason about absence.
///
/// Administrative notifications (a warning, a group announcement, a join
/// decision, a ban) have no switch and never appear here: they are not the
/// member's to silence.
class NotificationPref {
  /// Creates one switch.
  const NotificationPref({required this.kind, required this.enabled});

  /// Decodes one `my_notification_prefs` row.
  factory NotificationPref.fromJson(Map<String, Object?> json) =>
      NotificationPref(
        kind: json['kind']! as String,
        // A row that somehow lost its value is the product default: on.
        enabled: (json['enabled'] as bool?) ?? true,
      );

  /// The server's kind name (`encouragement`, `bidding`, …).
  final String kind;

  /// Whether the member wants notifications of this kind.
  final bool enabled;

  /// The same switch with a new value, for an optimistic toggle.
  NotificationPref copyWith({bool? enabled}) =>
      NotificationPref(kind: kind, enabled: enabled ?? this.enabled);
}
