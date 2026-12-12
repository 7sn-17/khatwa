/// The three numbers on the board's top card, as the server counts them.
///
/// "Active" is everything not implemented — new and in progress together —
/// which is exactly what the active list shows.
class SuggestionStats {
  /// Creates one snapshot.
  const SuggestionStats({
    required this.active,
    required this.inProgress,
    required this.done,
  });

  /// Decodes the `get_suggestion_stats` answer.
  factory SuggestionStats.fromJson(Map<String, Object?> json) =>
      SuggestionStats(
        active: (json['active'] as num?)?.toInt() ?? 0,
        inProgress: (json['in_progress'] as num?)?.toInt() ?? 0,
        done: (json['done'] as num?)?.toInt() ?? 0,
      );

  /// Everything not implemented.
  final int active;

  /// The active ones that are being worked on.
  final int inProgress;

  /// The implemented ones.
  final int done;

  /// Zeroes, for the first frame before the read lands.
  static const SuggestionStats empty = SuggestionStats(
    active: 0,
    inProgress: 0,
    done: 0,
  );
}
