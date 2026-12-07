/// What the UI shows about one member's day.
///
/// Lives in `core` so screens never import the data layer (PRD §8.3).
enum DayStatus {
  /// Finished today's wird.
  finished,

  /// Has a wird but has not finished it yet.
  pending,

  /// Did not read that day.
  missed,

  /// A freeze was used (a later phase); the streak neither rose nor fell.
  frozen,

  /// No wird was assigned (for example once the khatmah is complete).
  none,
}
