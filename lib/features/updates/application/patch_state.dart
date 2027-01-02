import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:khatwa/features/updates/application/patch_diagnostics.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';

part 'patch_state.freezed.dart';

/// Where the background OTA patch flow is.
enum PatchPhase {
  /// Nothing to do (no support, no patch, or waiting for the next check).
  idle,

  /// Reading the published patch catalog.
  checking,

  /// Downloading the patch file (resumable).
  downloading,

  /// Verifying and installing it for the next start.
  applying,

  /// Installed; it runs the next time the app is opened.
  pendingRestart,

  /// The last attempt failed; a later check retries quietly.
  failed,
}

/// The UI-facing state of the OTA patch flow, including the diagnostics the
/// Profile card shows so a silent failure is never actually silent.
@freezed
abstract class PatchState with _$PatchState {
  /// Creates a patch state.
  const factory PatchState({
    @Default(PatchPhase.idle) PatchPhase phase,
    @Default(0) int received,
    int? total,
    int? seq,
    String? notes,
    String? error,

    /// Why the last check failed, for the one honest sentence the UI shows.
    UpdateFailureKind? failureKind,

    // --- Diagnostics (Profile → OTA status) -------------------------------
    /// Whether this build can take patches (a host on Android 9+ arm64).
    @Default(false) bool supported,

    /// The catalog URL that was checked.
    String? catalogUrl,

    /// A human-readable outcome of the last check.
    String? result,

    /// When the last check finished.
    DateTime? checkedAt,

    /// When the next background check may run.
    DateTime? nextCheckAt,

    /// The installed build (`versionCode`) and its marketing name.
    int? installedBuild,
    String? installedName,

    /// The host's patch strategy (`so` / `bytecode`) and signing flag.
    String? strategy,
    @Default(false) bool signed,

    /// The highest sequence this device already accepted.
    int? acceptedSeq,

    /// The `seq` of the patch the running session booted (null = none).
    int? runningSeq,

    /// The last cold-start diagnostic (`patched`, `noPatch`, …).
    String? bootStatus,
    bool? bootHealthy,

    /// The native engine's developer message for the latest boot.
    String? bootMessage,

    /// Consecutive failed starts counted by the native engine.
    int? bootCrashCount,

    /// When the native engine recorded the latest boot decision.
    DateTime? bootRecordedAt,

    /// Classified reason for the latest boot (persisted across launches).
    PatchBootReason? bootReason,

    /// The last patch sequence known to have been installed/run.
    int? lastKnownSeq,

    /// Whether the staged `.fptc` file was present (null when unknown).
    bool? patchFilePresent,

    /// Why the last silent recovery was requested.
    PatchBootReason? lastRecoveryReason,

    /// When the last silent recovery was attempted.
    DateTime? lastRecoveryAt,

    /// Outcome code of the last recovery attempt.
    String? lastRecoveryResult,

    /// Whether the last recovery attempt installed a patch.
    bool? lastRecoverySucceeded,

    /// The engine's reply to the last install attempt.
    String? applyResult,

    /// True when the last check was requested by the user (the banner shows
    /// progress and failures instead of staying quiet).
    @Default(false) bool forced,

    /// True for an automatic recovery check: it runs in the background with no
    /// banner, toast or dialog.
    @Default(false) bool silent,
  }) = _PatchState;

  const PatchState._();

  /// Whether an update is in flight.
  bool get busy =>
      phase == PatchPhase.checking ||
      phase == PatchPhase.downloading ||
      phase == PatchPhase.applying;

  /// Whether the progress strip should be shown: a download or install is in
  /// flight, a patch is ready for the next launch, or a **manual** check is
  /// running / failed (so a tap always gives feedback). A quiet background
  /// check is deliberately excluded so the strip never flashes on a resume.
  bool get shouldShowBanner =>
      !silent &&
      (phase == PatchPhase.downloading ||
          phase == PatchPhase.applying ||
          phase == PatchPhase.pendingRestart ||
          (forced &&
              (phase == PatchPhase.checking || phase == PatchPhase.failed)));

  /// Whether a downloaded patch is waiting for a restart.
  bool get pendingRestart => phase == PatchPhase.pendingRestart;

  /// Download progress in 0..1, or null when the size is unknown.
  double? get progress {
    final size = total;
    if (size == null || size <= 0) return null;
    final value = received / size;
    if (value <= 0) return 0;
    if (value >= 1) return 1;
    return value;
  }
}
