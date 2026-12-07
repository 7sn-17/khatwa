/// One failed step from the app startup sequence.
///
/// Startup failures are surfaced on an on-screen error card so a device with no
/// connected PC (no `adb logcat`) can still report the exact cause.
class StartupFailure {
  /// Creates a [StartupFailure].
  const StartupFailure({
    required this.step,
    required this.critical,
    required this.message,
  });

  /// Short identifier of the step that failed (for example `supabase`).
  final String step;

  /// Whether the app cannot run at all until this step succeeds.
  ///
  /// Non-critical steps (Firebase, FCM — Phase 1.5) may be skipped so the app
  /// still opens.
  final bool critical;

  /// The exception or error text. Never contains a secret value.
  final String message;

  /// A one-line, copyable description used on the error screen.
  String describe() => '[${critical ? 'FATAL' : 'WARN'}] $step: $message';
}
