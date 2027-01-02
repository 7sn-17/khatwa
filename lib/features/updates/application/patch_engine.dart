import 'package:flutter/foundation.dart';
import 'package:flutter_patcher/flutter_patcher.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'patch_engine.g.dart';

/// The result of handing a downloaded patch file to the native engine.
class PatchApplyOutcome {
  /// Creates an outcome.
  const PatchApplyOutcome({required this.ok, this.error, this.message});

  /// Whether the file was installed (it runs from the next cold start).
  final bool ok;

  /// The engine's error code when [ok] is false (`signatureInvalid`,
  /// `blacklisted`, `invalidArgs`, `ioError`, …).
  final String? error;

  /// A developer-facing description; never shown to users.
  final String? message;
}

/// How the latest cold start handled the installed patch.
class PatchBootReport {
  /// Creates a boot report.
  const PatchBootReport({
    this.patchSeq,
    this.healthy = true,
    this.status = 'noPatch',
    this.message,
    this.crashCount,
    this.recordedAt,
  });

  /// The `seq` of the patch this start is running, or null when none.
  final int? patchSeq;

  /// Whether the start was healthy (the patch loaded and drew its first frame).
  final bool healthy;

  /// The engine's status name (`patched`, `noPatch`, `droppedCircuitBreaker`…).
  final String status;

  /// A developer-facing description.
  final String? message;

  /// Consecutive failed starts counted for the patch, when the engine reports
  /// one (`soBootFailed`, `bytecodeBootFailed`, `droppedCircuitBreaker`).
  final int? crashCount;

  /// When the native engine recorded this boot decision.
  final DateTime? recordedAt;
}

/// What the host says about this install: the build it targets and how it
/// takes patches. Empty when the build is not a patch host.
class PatchTargetInfo {
  /// Creates a target description.
  const PatchTargetInfo({
    this.strategy,
    this.versionCode,
    this.acceptedSeq = 0,
    this.signed = false,
  });

  /// `so` or `bytecode`; null when the build is not a patch host.
  final String? strategy;

  /// The `versionCode` the host was built for.
  final String? versionCode;

  /// The highest sequence this device has already accepted.
  final int acceptedSeq;

  /// Whether the host only installs signed patch files.
  final bool signed;
}

/// The device-side OTA engine.
///
/// Behind an interface so the controller and the tests never talk to the native
/// plugin directly, and so the whole flow can be exercised with a fake engine.
abstract interface class PatchEngine {
  /// Whether this install can receive patches (a host build on Android 9+).
  Future<bool> isAvailable();

  /// The host details (strategy, accepted sequence, signing), or an empty
  /// description when the build is not a patch host.
  Future<PatchTargetInfo> target();

  /// Installs the patch file at [path] for the next cold start.
  Future<PatchApplyOutcome> applyFile(String path);

  /// How the current cold start handled the installed patch.
  Future<PatchBootReport> lastBoot();

  /// Removes the installed patch (the next cold start runs the built-in code).
  Future<void> rollback();

  /// Clears this device's local patch blacklist and failure counters.
  ///
  /// Used by the silent recovery path after a circuit-breaker rollback so the
  /// next install attempt is not rejected as blacklisted.
  Future<void> clearBlacklist();
}

/// The real engine, backed by `flutter_patcher`.
///
/// Every method is defensive: on a plain (non-host) build or any other platform
/// the plugin reports "unavailable", and this class turns that into a clean,
/// absent result instead of an exception, so a plugin problem can never crash
/// the app.
class FlutterPatcherEngine implements PatchEngine {
  @override
  Future<bool> isAvailable() async {
    try {
      return await FlutterPatcher.isAvailable;
    } on Object catch (error) {
      _log('isAvailable', error);
      return false;
    }
  }

  @override
  Future<PatchTargetInfo> target() async {
    try {
      final target = await FlutterPatcher.patchTarget;
      return PatchTargetInfo(
        strategy: target.strategy,
        versionCode: target.versionCode,
        acceptedSeq: target.acceptedSeq,
        signed: target.signed,
      );
    } on Object catch (error) {
      // Expected on a build that cannot take patches.
      _log('target', error);
      return const PatchTargetInfo();
    }
  }

  @override
  Future<PatchApplyOutcome> applyFile(String path) async {
    try {
      final result = await FlutterPatcher.applyPatchFile(path);
      return PatchApplyOutcome(
        ok: result.ok,
        error: result.error?.name,
        message: result.message,
      );
    } on Object catch (error) {
      _log('applyFile', error);
      return PatchApplyOutcome(ok: false, error: 'unknown', message: '$error');
    }
  }

  @override
  Future<PatchBootReport> lastBoot() async {
    try {
      final diagnostic = await FlutterPatcher.lastBootDiagnostic;
      if (diagnostic == null) return const PatchBootReport(status: 'none');
      return PatchBootReport(
        patchSeq: int.tryParse(diagnostic.patchVersion ?? ''),
        healthy: diagnostic.isHealthy,
        status: diagnostic.status.name,
        message: diagnostic.message,
        crashCount: diagnostic.crashCount,
        recordedAt: diagnostic.recordedAt,
      );
    } on Object catch (error) {
      _log('lastBoot', error);
      return const PatchBootReport(status: 'unknown', healthy: false);
    }
  }

  @override
  Future<void> rollback() async {
    try {
      await FlutterPatcher.rollback();
    } on Object catch (error) {
      _log('rollback', error);
    }
  }

  @override
  Future<void> clearBlacklist() async {
    try {
      await FlutterPatcher.clearBlacklist();
    } on Object catch (error) {
      _log('clearBlacklist', error);
    }
  }

  void _log(String what, Object error) {
    debugPrint('flutter_patcher $what skipped: $error');
  }
}

/// The OTA engine the app uses; overridden with a fake in tests.
@Riverpod(keepAlive: true)
PatchEngine patchEngine(Ref ref) => FlutterPatcherEngine();
