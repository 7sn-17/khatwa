import 'package:freezed_annotation/freezed_annotation.dart';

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

/// The UI-facing state of the OTA patch flow.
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
    @Default(false) bool supported,
  }) = _PatchState;

  const PatchState._();

  /// Whether an update is in flight (drives the progress banner).
  bool get busy =>
      phase == PatchPhase.checking ||
      phase == PatchPhase.downloading ||
      phase == PatchPhase.applying;

  /// Whether the progress strip should be shown: a download or install is in
  /// flight, or a patch is ready for the next launch. The quick catalog check
  /// is deliberately excluded so the strip never flashes on a resume.
  bool get shouldShowBanner =>
      phase == PatchPhase.downloading ||
      phase == PatchPhase.applying ||
      phase == PatchPhase.pendingRestart;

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
