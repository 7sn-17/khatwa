import 'package:khatwa/features/updates/application/patch_engine.dart';

/// Why the latest cold start left the app without its installed OTA patch, or
/// that the start was healthy.
///
/// Stored in SharedPreferences so the Profile diagnostics card can explain a
/// rollback or a missing patch file without guessing, even after the app
/// process restarted.
enum PatchBootReason {
  /// A patch is running normally (and its staged file is present when known).
  healthy,

  /// No patch was ever installed on this build; a normal fresh start.
  noPatch,

  /// A known patch is gone (rolled back, withdrawn, or the native active
  /// record disappeared) while no patch is running.
  missingPatch,

  /// The native engine failed to load the patch and the staged `.fptc` file is
  /// missing or unreadable; with the raised crash threshold the active patch is
  /// still available for a same-sequence reinstall.
  missingFile,

  /// `maxCrashCount` was reached and the native engine blacklisted the patch.
  circuitBreaker,

  /// A start with the patch failed below the crash threshold (for example the
  /// process was killed before the first frame).
  bootFailed,

  /// Android SO hosts could not install the loader hook; the built-in code ran
  /// and the patch was retained.
  hookFailed,

  /// The app was upgraded and the patch belonged to the previous host build.
  versionMismatch,

  /// The engine reported an unclassified unhealthy start.
  unknown,
}

/// Pure classification of one cold-start patch report.
///
/// [lastKnownSeq] and [hadPending] let a missing patch be told apart from a
/// fresh install; [stagedFilePresent] is null when no filename was recorded by
/// an older install.
PatchBootReason classifyPatchBoot({
  required PatchBootReport boot,
  required int lastKnownSeq,
  required bool hadPending,
  required bool? stagedFilePresent,
}) {
  if (!boot.healthy) {
    switch (boot.status) {
      case 'droppedCircuitBreaker':
        return PatchBootReason.circuitBreaker;
      case 'soBootFailed':
      case 'bytecodeBootFailed':
        return PatchBootReason.bootFailed;
      case 'hookInstallFailed':
        return PatchBootReason.hookFailed;
      case 'droppedVersionCodeMismatch':
        return PatchBootReason.versionMismatch;
      default:
        return (lastKnownSeq > 0 || hadPending || boot.patchSeq != null)
            ? PatchBootReason.unknown
            : PatchBootReason.noPatch;
    }
  }
  if (boot.patchSeq == null) {
    if (lastKnownSeq > 0 || hadPending) return PatchBootReason.missingPatch;
    return PatchBootReason.noPatch;
  }
  if (stagedFilePresent == false) return PatchBootReason.missingFile;
  return PatchBootReason.healthy;
}

/// Whether a boot reason warrants the silent background recovery check.
bool patchReasonNeedsRecovery(PatchBootReason reason) => switch (reason) {
  PatchBootReason.healthy || PatchBootReason.noPatch => false,
  _ => true,
};

/// Persisted local OTA diagnostic shown in the Profile updates card.
class PatchDiagnostic {
  /// Creates a diagnostic snapshot.
  const PatchDiagnostic({
    this.bootStatus,
    this.bootHealthy,
    this.bootPatchSeq,
    this.bootMessage,
    this.bootCrashCount,
    this.bootRecordedAt,
    this.bootReason,
    this.stagedFilePresent,
    this.bootSeenAt,
    this.lastKnownSeq,
    this.recoveryPending = false,
    this.recoveryReason,
    this.recoveryAt,
    this.recoveryResult,
    this.recoverySucceeded,
  });

  /// Native boot status name (`patched`, `droppedCircuitBreaker`, …).
  final String? bootStatus;

  /// Whether the native boot status was healthy.
  final bool? bootHealthy;

  /// The patch sequence involved in the boot decision.
  final int? bootPatchSeq;

  /// The native engine's developer message, when any.
  final String? bootMessage;

  /// Consecutive failed starts counted for the patch.
  final int? bootCrashCount;

  /// When the native engine recorded the boot decision.
  final DateTime? bootRecordedAt;

  /// Classified explanation of the latest boot.
  final PatchBootReason? bootReason;

  /// Whether the staged `.fptc` file was present when checked (null unknown).
  final bool? stagedFilePresent;

  /// When the app observed this boot.
  final DateTime? bootSeenAt;

  /// The last patch sequence known to have been installed/run.
  final int? lastKnownSeq;

  /// Whether an automatic recovery check is still owed.
  final bool recoveryPending;

  /// Why recovery was requested.
  final PatchBootReason? recoveryReason;

  /// When recovery was last attempted.
  final DateTime? recoveryAt;

  /// The recovery outcome code (`installed:900`, `noPatch`, `invalidArgs`, …).
  final String? recoveryResult;

  /// Whether the last recovery installed a patch.
  final bool? recoverySucceeded;

  /// Returns a copy with selected fields replaced.
  PatchDiagnostic copyWith({
    String? bootStatus,
    bool? bootHealthy,
    int? bootPatchSeq,
    String? bootMessage,
    int? bootCrashCount,
    DateTime? bootRecordedAt,
    PatchBootReason? bootReason,
    bool? stagedFilePresent,
    DateTime? bootSeenAt,
    int? lastKnownSeq,
    bool? recoveryPending,
    PatchBootReason? recoveryReason,
    DateTime? recoveryAt,
    String? recoveryResult,
    bool? recoverySucceeded,
  }) => PatchDiagnostic(
    bootStatus: bootStatus ?? this.bootStatus,
    bootHealthy: bootHealthy ?? this.bootHealthy,
    bootPatchSeq: bootPatchSeq ?? this.bootPatchSeq,
    bootMessage: bootMessage ?? this.bootMessage,
    bootCrashCount: bootCrashCount ?? this.bootCrashCount,
    bootRecordedAt: bootRecordedAt ?? this.bootRecordedAt,
    bootReason: bootReason ?? this.bootReason,
    stagedFilePresent: stagedFilePresent ?? this.stagedFilePresent,
    bootSeenAt: bootSeenAt ?? this.bootSeenAt,
    lastKnownSeq: lastKnownSeq ?? this.lastKnownSeq,
    recoveryPending: recoveryPending ?? this.recoveryPending,
    recoveryReason: recoveryReason ?? this.recoveryReason,
    recoveryAt: recoveryAt ?? this.recoveryAt,
    recoveryResult: recoveryResult ?? this.recoveryResult,
    recoverySucceeded: recoverySucceeded ?? this.recoverySucceeded,
  );

  /// Serializes to the JSON map stored in SharedPreferences.
  Map<String, Object?> toJson() => <String, Object?>{
    if (bootStatus != null) 'bootStatus': bootStatus,
    if (bootHealthy != null) 'bootHealthy': bootHealthy,
    if (bootPatchSeq != null) 'bootPatchSeq': bootPatchSeq,
    if (bootMessage != null) 'bootMessage': bootMessage,
    if (bootCrashCount != null) 'bootCrashCount': bootCrashCount,
    if (bootRecordedAt != null)
      'bootRecordedAt': bootRecordedAt!.millisecondsSinceEpoch,
    if (bootReason != null) 'bootReason': bootReason!.name,
    if (stagedFilePresent != null) 'stagedFilePresent': stagedFilePresent,
    if (bootSeenAt != null) 'bootSeenAt': bootSeenAt!.millisecondsSinceEpoch,
    if (lastKnownSeq != null) 'lastKnownSeq': lastKnownSeq,
    'recoveryPending': recoveryPending,
    if (recoveryReason != null) 'recoveryReason': recoveryReason!.name,
    if (recoveryAt != null) 'recoveryAt': recoveryAt!.millisecondsSinceEpoch,
    if (recoveryResult != null) 'recoveryResult': recoveryResult,
    if (recoverySucceeded != null) 'recoverySucceeded': recoverySucceeded,
  };

  /// Parses the persisted map; malformed values become null instead of
  /// breaking startup diagnostics.
  factory PatchDiagnostic.fromJson(Map<String, Object?> json) {
    T? asT<T>(Object? value) => value is T ? value : null;
    DateTime? time(Object? value) =>
        value is int ? DateTime.fromMillisecondsSinceEpoch(value) : null;
    PatchBootReason? reason(Object? value) {
      if (value is! String) return null;
      for (final candidate in PatchBootReason.values) {
        if (candidate.name == value) return candidate;
      }
      return null;
    }

    return PatchDiagnostic(
      bootStatus: asT<String>(json['bootStatus']),
      bootHealthy: asT<bool>(json['bootHealthy']),
      bootPatchSeq: asT<int>(json['bootPatchSeq']),
      bootMessage: asT<String>(json['bootMessage']),
      bootCrashCount: asT<int>(json['bootCrashCount']),
      bootRecordedAt: time(json['bootRecordedAt']),
      bootReason: reason(json['bootReason']),
      stagedFilePresent: asT<bool>(json['stagedFilePresent']),
      bootSeenAt: time(json['bootSeenAt']),
      lastKnownSeq: asT<int>(json['lastKnownSeq']),
      recoveryPending: json['recoveryPending'] == true,
      recoveryReason: reason(json['recoveryReason']),
      recoveryAt: time(json['recoveryAt']),
      recoveryResult: asT<String>(json['recoveryResult']),
      recoverySucceeded: asT<bool>(json['recoverySucceeded']),
    );
  }
}
