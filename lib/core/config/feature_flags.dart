/// Compile-time switches for buttons whose place exists but whose feature is a
/// later phase (bidding/ranking/"Keep it up" are Phase 4).
///
/// They stay off in normal builds; a dev build can reveal a reserved slot with
/// `--dart-define=KHATWA_FEATURE_BIDDING=true` (etc.) without editing a screen.
/// They are `final`, not `const`, so a guarded widget is not treated as dead
/// code by the analyzer.
abstract final class FeatureFlags {
  const FeatureFlags._();

  /// Bidding on future pages (Phase 4).
  static final bool bidding = _flag('KHATWA_FEATURE_BIDDING');

  /// The "keep it up" nudge to a friend (Phase 4).
  static final bool keepItUp = _flag('KHATWA_FEATURE_KEEP_IT_UP');

  /// Daily/weekly/monthly ranking (Phase 4).
  static final bool ranking = _flag('KHATWA_FEATURE_RANKING');

  static bool _flag(String name) => bool.fromEnvironment(name);
}
