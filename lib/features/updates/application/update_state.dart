import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

part 'update_state.freezed.dart';

/// Lifecycle of an update check.
enum UpdateStatus { idle, checking, upToDate, available, failed }

/// The UI-facing state of the update checker.
@freezed
abstract class UpdateState with _$UpdateState {
  /// Creates an update state.
  const factory UpdateState({
    @Default(UpdateStatus.idle) UpdateStatus status,
    UpdateManifest? manifest,
    UpdateSource? source,
    DateTime? lastChecked,
    int? skippedVersionCode,
    String? error,

    /// Why a failed check failed, for the one honest sentence the UI shows.
    UpdateFailureKind? errorKind,
    @Default(0) int requestId,
  }) = _UpdateState;

  const UpdateState._();

  /// Whether a newer release is available and should be presented.
  bool get hasUpdate => status == UpdateStatus.available && manifest != null;

  /// Whether a check is currently running.
  bool get isChecking => status == UpdateStatus.checking;
}
