import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_diagnostics.dart';
import 'package:khatwa/features/updates/application/patch_engine.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';
import 'package:khatwa/features/updates/data/patch_downloader.dart';
import 'package:khatwa/features/updates/data/patch_repository.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';
import 'package:khatwa/features/updates/domain/patch_manifest.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'patch_controller.g.dart';

/// Cap on a single engine call, so a stuck platform channel can never hang the
/// whole update sequence.
const Duration _engineTimeout = Duration(seconds: 10);

/// The patch repository, sharing the keep-alive update HTTP client and the
/// same ordered mirror list as the full-APK manifest.
@Riverpod(keepAlive: true)
PatchRepository patchRepository(Ref ref) => PatchRepository(
  ref.watch(updateHttpClientProvider),
  mirrors: ref.watch(updateMirrorsProvider),
);

/// The resumable patch downloader, sharing the keep-alive HTTP client.
///
/// Keep-alive so the client it holds can never be closed while a 3.5 MB
/// transfer is in flight.
@Riverpod(keepAlive: true)
PatchDownloader patchDownloader(Ref ref) =>
    PatchDownloader(ref.watch(updateHttpClientProvider));

/// Where downloaded patch files are staged.
///
/// Application support (not cache) so a partial download survives cache
/// eviction and can resume; a provider so tests never touch `path_provider`.
@riverpod
Future<Directory> patchDirectory(Ref ref) async {
  final support = await getApplicationSupportDirectory();
  final dir = Directory('${support.path}/ota');
  if (!dir.existsSync()) dir.createSync(recursive: true);
  return dir;
}

/// Background OTA patches: find a patch for the installed build, download it
/// resumably, install it atomically, and remember it so the app can say what
/// changed after the restart that runs it.
///
/// Failure is always soft: a patch never blocks the app. The native engine owns
/// rollback — a patch that fails to boot is turned off and blacklisted, and the
/// built-in code runs again. Every check records what happened in the state so
/// the Profile's status card can show it.
///
/// If the native engine rolls a patch back, blacklists it, or its staged file
/// disappears, the next cold start immediately runs a **silent** recovery check
/// (bypassing the cold-start floor and the cooldown): it clears a local
/// blacklist when needed, re-downloads/reuses the latest cumulative patch and
/// applies it for the following start. The recovery never shows a banner,
/// toast, dialog or notification.
@riverpod
class PatchController extends _$PatchController {
  /// Timestamp of the last completed check (gates *resume* checks only).
  static const String lastCheckKey = 'patch_last_check_ms';

  /// The `seq` we installed and have not announced yet.
  static const String pendingSeqKey = 'patch_pending_seq';

  /// The notes of the pending patch, shown after the restart.
  static const String pendingNotesKey = 'patch_pending_notes';

  /// The pending patch's base marketing version.
  static const String pendingVersionKey = 'patch_pending_version';

  /// The highest `seq` already announced by the "what's new" dialog.
  static const String announcedSeqKey = 'patch_announced_seq';

  /// The last patch sequence known to be installed/running on this device.
  /// Kept even after the native active record disappears so a rollback or
  /// missing patch is detected on the next boot.
  static const String lastKnownSeqKey = 'patch_last_known_seq';

  /// The staged `.fptc` file name we installed last, used to detect a missing
  /// staged file after storage cleanup/low space.
  static const String installedFileNameKey = 'patch_installed_file';

  /// Persisted local boot/recovery diagnostic JSON for the updates card.
  static const String diagnosticKey = 'patch_diagnostic_v1';

  /// Set on the very first launch, so a fresh install is never announced.
  static const String launchedKey = 'app_has_launched';

  /// How long a *completed* check is trusted before the next resume re-checks.
  /// A cold start uses [coldStartFloor] instead, so a hotfix is never delayed
  /// by this.
  static const Duration cooldown = Duration(minutes: 30);

  /// How recently a check may have run for a **cold start** to skip it. A
  /// hotfix still lands within minutes, but an app that Android kills and
  /// reopens all day no longer re-reads the catalog on every single launch.
  static const Duration coldStartFloor = Duration(minutes: 5);

  Future<void>? _inFlight;
  bool _cancelled = false;

  /// This process's share of a small random spread added to [coldStartFloor],
  /// so a fleet that launches together does not hit one mirror at the same
  /// second. See [checkOnStart].
  int _jitterSeconds = 0;

  /// True when the latest boot found a rolled-back, blacklisted, missing or
  /// failed patch that needs an immediate silent recovery check.
  bool _recoveryPending = false;

  /// Why recovery is owed, for persisted diagnostics.
  PatchBootReason? _recoveryReason;

  @override
  PatchState build() {
    _jitterSeconds = math.Random().nextInt(180);
    var diag = const PatchDiagnostic();
    try {
      diag = _readDiagnostic(ref.read(sharedPreferencesProvider));
    } on Object {
      // Preferences are not ready yet; defaults are safe.
    }
    _recoveryPending = diag.recoveryPending;
    _recoveryReason = diag.recoveryReason ?? diag.bootReason;
    return PatchState(
      catalogUrl: PatchRepository.defaultCatalogUrl,
      bootStatus: diag.bootStatus,
      bootHealthy: diag.bootHealthy,
      bootMessage: diag.bootMessage,
      bootCrashCount: diag.bootCrashCount,
      bootRecordedAt: diag.bootRecordedAt,
      bootReason: diag.bootReason,
      runningSeq: diag.bootPatchSeq,
      lastKnownSeq: diag.lastKnownSeq,
      patchFilePresent: diag.stagedFilePresent,
      lastRecoveryReason: diag.recoveryReason,
      lastRecoveryAt: diag.recoveryAt,
      lastRecoveryResult: diag.recoveryResult,
      lastRecoverySucceeded: diag.recoverySucceeded,
    );
  }

  /// The first thing the app does on each cold start: record the engine's boot
  /// report, decide whether a just-applied patch needs announcing, and return
  /// what to show.
  ///
  /// This also plants the "first launch" marker, so the announcement rules can
  /// refuse to announce anything on a fresh install. It is bounded by a timeout
  /// so it can never hold up the background checks behind it.
  Future<WhatsNew?> boot() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final engine = ref.read(patchEngineProvider);

    final hasLaunched = prefs.getBool(launchedKey) ?? false;
    if (!hasLaunched) await prefs.setBool(launchedKey, true);

    var target = const PatchTargetInfo();
    var available = false;
    // A 32-bit install is not a patch host at all (see [_run]): do not even ask
    // the engine about it.
    if (_isPatchHost) {
      try {
        available = await engine.isAvailable().timeout(_engineTimeout);
        if (available) {
          target = await engine.target().timeout(_engineTimeout);
        }
      } on Object {
        available = false;
      }
    }
    state = state.copyWith(
      supported: available,
      strategy: target.strategy,
      signed: target.signed,
      acceptedSeq: target.acceptedSeq,
      silent: false,
    );

    var boot = const PatchBootReport(status: 'none');
    if (available) {
      try {
        boot = await engine.lastBoot().timeout(_engineTimeout);
      } on Object {
        boot = const PatchBootReport(status: 'timeout', healthy: false);
      }
    }

    final oldDiag = _readDiagnostic(prefs);
    var lastKnownSeq = prefs.getInt(lastKnownSeqKey) ?? 0;
    final hadPending = prefs.containsKey(pendingSeqKey);
    final stagedFilePresent = await _checkStagedFile(prefs);
    final reason = classifyPatchBoot(
      boot: boot,
      lastKnownSeq: lastKnownSeq,
      hadPending: hadPending,
      stagedFilePresent: stagedFilePresent,
    );
    if (boot.healthy &&
        boot.patchSeq != null &&
        boot.patchSeq != lastKnownSeq) {
      lastKnownSeq = boot.patchSeq!;
      await prefs.setInt(lastKnownSeqKey, lastKnownSeq);
    }
    final recoveryPending = patchReasonNeedsRecovery(reason);
    final now = DateTime.now();
    final diag = PatchDiagnostic(
      bootStatus: boot.status,
      bootHealthy: boot.healthy,
      bootPatchSeq: boot.patchSeq,
      bootMessage: boot.message,
      bootCrashCount: boot.crashCount,
      bootRecordedAt: boot.recordedAt,
      bootReason: reason,
      stagedFilePresent: stagedFilePresent,
      bootSeenAt: now,
      lastKnownSeq: lastKnownSeq,
      recoveryPending: recoveryPending,
      recoveryReason: recoveryPending ? reason : oldDiag.recoveryReason,
      recoveryAt: oldDiag.recoveryAt,
      recoveryResult: oldDiag.recoveryResult,
      recoverySucceeded: oldDiag.recoverySucceeded,
    );
    await _saveDiagnostic(prefs, diag);
    _recoveryPending = recoveryPending;
    _recoveryReason = recoveryPending ? reason : null;

    state = state.copyWith(
      bootStatus: boot.status,
      bootHealthy: boot.healthy,
      bootMessage: boot.message,
      bootCrashCount: boot.crashCount,
      bootRecordedAt: boot.recordedAt,
      bootReason: reason,
      runningSeq: boot.patchSeq,
      lastKnownSeq: lastKnownSeq,
      patchFilePresent: stagedFilePresent,
      lastRecoveryReason: diag.recoveryReason,
      lastRecoveryAt: diag.recoveryAt,
      lastRecoveryResult: diag.recoveryResult,
      lastRecoverySucceeded: diag.recoverySucceeded,
    );

    // A patch that failed to start (rolled back / blacklisted, or dropped by an
    // upgrade) is not news: forget it so it is never announced later. Its
    // silent recovery check runs right after boot in UpdateGate.
    if (!boot.healthy) {
      await _forgetPending(prefs);
      return null;
    }

    // No patch is running at all (withdrawn, cleared, or this device is below
    // the patch-ready Android version): nothing we installed will ever show.
    if (boot.patchSeq == null) {
      await _forgetPending(prefs);
      return null;
    }

    final pendingSeq = prefs.getInt(pendingSeqKey) ?? 0;
    final announcedSeq = prefs.getInt(announcedSeqKey) ?? 0;
    final announce = shouldAnnouncePatch(
      hasLaunchedBefore: hasLaunched,
      bootedSeq: boot.patchSeq,
      pendingSeq: pendingSeq,
      announcedSeq: announcedSeq,
      bootHealthy: boot.healthy,
    );
    if (!announce) return null;

    await prefs.setInt(announcedSeqKey, pendingSeq);
    final notes = prefs.getString(pendingNotesKey);
    final versionName = prefs.getString(pendingVersionKey);
    await _forgetPending(prefs);
    return WhatsNew(seq: pendingSeq, notes: notes, versionName: versionName);
  }

  /// Cold start: check unless one ran within [coldStartFloor], plus this
  /// process's share of a small random spread — so a fleet that opens the app
  /// at the same time (a morning routine, a push) does not hit one mirror at
  /// same second. The full-APK updater's hour-long cooldown must never silence
  /// the OTA channel, which is why this floor is minutes, not an hour.
  ///
  /// A boot that found a rolled-back/blacklisted/missing patch bypasses both
  /// the floor and the jitter so recovery starts on this same cold start.
  Future<void> checkOnStart() async {
    if (_recoveryPending) {
      await _execute(force: false, ignoreCooldown: true, recovery: true);
      return;
    }
    final prefs = ref.read(sharedPreferencesProvider);
    final floor = coldStartFloor + Duration(seconds: _jitterSeconds);
    if (_isRecent(prefs.getInt(lastCheckKey), floor)) return;
    await _execute(force: false, ignoreCooldown: true);
  }

  /// Resume: honour the [cooldown], except while a silent recovery is still
  /// owed from the latest boot.
  Future<void> maybeApply() async {
    if (_recoveryPending) {
      await _execute(force: false, ignoreCooldown: true, recovery: true);
      return;
    }
    await _execute(force: false, ignoreCooldown: false);
  }

  /// A user-requested check: bypasses the cooldown and surfaces the outcome.
  /// Returns the summary the caller can show, or an empty string when the check
  /// failed — the caller renders the localized [PatchState.failureKind] then.
  Future<String> checkNow() async {
    await _execute(
      force: true,
      ignoreCooldown: true,
      recovery: _recoveryPending,
    );
    return state.result ?? '';
  }

  /// Asks a running download to stop (used when the app goes to background).
  void cancel() => _cancelled = true;

  /// Whether this install can ever take a patch.
  ///
  /// Only the **arm64** build is a patch host: `flutter_patcher` builds a host
  /// for a single architecture, and its patch files are named after it
  /// (`<versionCode>-arm64-v8a.fptc`). A 32-bit install therefore has no patch
  /// that could ever apply, and must never download one — this is the rule, in
  /// one place, for both the boot report and every check.
  bool get _isPatchHost => ref.read(androidAbiProvider) == AndroidAbi.arm64;

  Future<void> _execute({
    required bool force,
    required bool ignoreCooldown,
    bool recovery = false,
  }) async {
    final running = _inFlight;
    if (running != null) {
      await running;
      return;
    }
    final run = _run(
      force: force,
      ignoreCooldown: ignoreCooldown,
      recovery: recovery,
    );
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) _inFlight = null;
    }
  }

  Future<void> _run({
    required bool force,
    required bool ignoreCooldown,
    required bool recovery,
  }) async {
    _cancelled = false;
    final prefs = ref.read(sharedPreferencesProvider);
    final engine = ref.read(patchEngineProvider);
    final silent = recovery && !force;

    // Only the 64-bit build is an OTA host. `flutter_patcher` builds a single
    // ABI (arm64-v8a) and names every patch file after it, so a 32-bit install
    // has no patch that could ever apply to it — it must never look for one,
    // and must never be handed the arm64 one. The engine would refuse anyway;
    // saying so here, first, is what makes the rule provable instead of
    // incidental.
    if (!_isPatchHost) {
      state = state.copyWith(supported: false, silent: silent);
      await _finish(
        'هذه النسخة لا تدعم التحديثات السريعة.',
        scheduleNext: false,
      );
      return;
    }

    if (!recovery &&
        !ignoreCooldown &&
        _isRecent(prefs.getInt(lastCheckKey), cooldown)) {
      return;
    }

    final now = DateTime.now();
    state = state.copyWith(
      phase: PatchPhase.checking,
      error: null,
      result: null,
      forced: force,
      silent: silent,
      catalogUrl: PatchRepository.defaultCatalogUrl,
      checkedAt: now,
    );

    try {
      final installed = await ref.read(installedVersionProvider.future);
      state = state.copyWith(
        installedBuild: installed.build,
        installedName: installed.label,
      );

      final available = await engine.isAvailable().timeout(_engineTimeout);
      state = state.copyWith(supported: available);
      if (!available) {
        if (recovery) {
          await _recordRecovery(
            prefs,
            result: 'unsupported',
            succeeded: false,
            keepPending: false,
          );
        }
        await _finish(
          'هذه النسخة لا تدعم التحديثات السريعة.',
          scheduleNext: false,
        );
        return;
      }

      final target = await engine.target().timeout(_engineTimeout);
      state = state.copyWith(
        strategy: target.strategy,
        signed: target.signed,
        acceptedSeq: target.acceptedSeq,
      );

      // Coordination: a newer full release supersedes any patch of this build.
      final update = ref.read(updateControllerProvider);
      if (update.hasUpdate) {
        final version = update.manifest?.versionName ?? '';
        await _rememberCheck(prefs);
        if (recovery) {
          await _recordRecovery(
            prefs,
            result: 'supersededByRelease',
            succeeded: false,
            keepPending: false,
          );
        }
        await _finish(
          'يتوفّر إصدار كامل أحدث ($version) — التحديث الكامل يتقدّم على '
          'التحديث السريع.',
        );
        return;
      }

      if (installed.build <= 0) {
        await _finish('تعذّر قراءة رقم إصدار التطبيق.');
        return;
      }

      final repository = ref.read(patchRepositoryProvider);
      final catalog = await repository.fetch();
      if (catalog.patches.isEmpty) {
        await _rememberCheck(prefs);
        if (recovery) {
          await _recordRecovery(
            prefs,
            result: repository.lastMissing ? 'noCatalog' : 'noPatch',
            succeeded: false,
            keepPending: false,
          );
        }
        await _finish(
          repository.lastMissing
              ? 'لم يُنشر أي تحديث سريع بعد.'
              : 'لا يوجد تحديث سريع لهذا الإصدار (${installed.build}).',
        );
        return;
      }

      final patch = recovery
          ? _recoveryCandidate(catalog, installed.build)
          : catalog.candidateFor(
              installedVersionCode: installed.build,
              acceptedSeq: target.acceptedSeq,
            );
      if (patch == null) {
        await _rememberCheck(prefs);
        if (recovery) {
          await _recordRecovery(
            prefs,
            result: 'noPatch',
            succeeded: false,
            keepPending: false,
          );
        }
        await _finish(
          'لا يوجد تحديث سريع لهذا الإصدار (${installed.build}، '
          'المقبول: ${target.acceptedSeq}).',
        );
        return;
      }

      state = state.copyWith(result: 'وُجد تحديث سريع (seq: ${patch.seq}).');
      await _downloadAndInstall(patch, prefs: prefs, recovery: recovery);
    } on UpdateFailure catch (failure) {
      // Every mirror failed. Leave the timestamp untouched so the next check
      // retries, and record only the one honest cause: the UI localizes
      // [failureKind] and never learns which mirrors were tried.
      state = state.copyWith(
        phase: PatchPhase.failed,
        failureKind: failure.kind,
        error: failure.detail,
        result: null,
        checkedAt: DateTime.now(),
      );
      if (recovery) {
        await _recordRecovery(
          prefs,
          result: 'failure:${failure.kind.name}',
          succeeded: false,
          keepPending: true,
        );
      }
    } on PatchException catch (error) {
      // The catalog was readable but the patch file itself could not be
      // fetched; from the user's side that is also "the server".
      state = state.copyWith(
        phase: PatchPhase.failed,
        failureKind: UpdateFailureKind.server,
        error: error.message,
        result: null,
        checkedAt: DateTime.now(),
      );
      if (recovery) {
        await _recordRecovery(
          prefs,
          result: 'download:${error.message}',
          succeeded: false,
          keepPending: true,
        );
      }
    } on Object catch (error) {
      // Leave the timestamp untouched so the next check retries.
      state = state.copyWith(
        phase: PatchPhase.failed,
        failureKind: UpdateFailureKind.unknown,
        error: '$error',
        result: null,
        checkedAt: DateTime.now(),
      );
      if (recovery) {
        await _recordRecovery(
          prefs,
          result: 'error:$error',
          succeeded: false,
          keepPending: true,
        );
      }
    }
  }

  /// The catalog entry for this build, including a sequence the native engine
  /// already accepted: the active candidate can be reinstalled in place when
  /// its files went missing, and a higher sequence installs normally.
  PatchManifest? _recoveryCandidate(PatchCatalog catalog, int build) {
    final patch = catalog.patches[build];
    if (patch == null || patch.uri == null) return null;
    return patch;
  }

  Future<void> _downloadAndInstall(
    PatchManifest patch, {
    required SharedPreferences prefs,
    bool recovery = false,
  }) async {
    final engine = ref.read(patchEngineProvider);
    final directory = await ref.read(patchDirectoryProvider.future);
    final fileName = _fileNameFor(patch);
    final file = File('${directory.path}/$fileName');

    // A recovery can reuse the already-staged verified file when it survived;
    // if the file was deleted, the download below restores it.
    final canReuse =
        recovery &&
        file.existsSync() &&
        file.lengthSync() > 0 &&
        (patch.size == null || file.lengthSync() == patch.size);
    if (!canReuse) {
      state = state.copyWith(
        phase: PatchPhase.downloading,
        received: 0,
        total: patch.size,
        seq: patch.seq,
        notes: patch.notes,
        error: null,
      );

      var lastReported = 0;
      await ref
          .read(patchDownloaderProvider)
          .download(
            patch.uri!,
            destination: file,
            expectedSize: patch.size,
            isCancelled: () => _cancelled,
            onProgress: (received, total) {
              // Repaint at most every ~2%, so a fast link does not
              // thrash the UI.
              final size = total ?? patch.size ?? 0;
              final step = size <= 0 ? 0 : (size * 0.02).round();
              if (received - lastReported < step && received != size) return;
              lastReported = received;
              state = state.copyWith(received: received, total: total);
            },
          );

      if (_cancelled) {
        state = state.copyWith(phase: PatchPhase.idle);
        return;
      }
    } else {
      final size = patch.size ?? file.lengthSync();
      state = state.copyWith(
        phase: PatchPhase.applying,
        received: size,
        total: size,
        seq: patch.seq,
        notes: patch.notes,
        error: null,
      );
    }

    state = state.copyWith(phase: PatchPhase.applying);
    if (recovery && _recoveryReason == PatchBootReason.circuitBreaker) {
      await engine.clearBlacklist();
    }
    var outcome = await engine
        .applyFile(file.path)
        .timeout(
          const Duration(minutes: 3),
          onTimeout: () => const PatchApplyOutcome(
            ok: false,
            error: 'timeout',
            message: 'install timed out',
          ),
        );
    if (!outcome.ok && recovery && outcome.error == 'blacklisted') {
      // The boot report was a circuit-breaker rollback or the local blacklist
      // still holds this file: clear it and give the same verified file one
      // chance.
      await engine.clearBlacklist();
      outcome = await engine
          .applyFile(file.path)
          .timeout(
            const Duration(minutes: 3),
            onTimeout: () => const PatchApplyOutcome(
              ok: false,
              error: 'timeout',
              message: 'install timed out',
            ),
          );
    }
    state = state.copyWith(applyResult: outcome.error ?? 'ok');

    if (!outcome.ok) {
      if (recovery) {
        await _recordRecovery(
          prefs,
          result: outcome.error ?? 'applyFailed',
          succeeded: false,
          keepPending: true,
        );
        state = state.copyWith(
          phase: PatchPhase.failed,
          error: outcome.error,
          result: 'تعذّرت استعادة التحديث السريع (${outcome.error}).',
          checkedAt: DateTime.now(),
        );
      } else {
        await _rememberCheck(prefs);
        state = state.copyWith(
          phase: PatchPhase.failed,
          error: outcome.error,
          result: 'رُفض التحديث السريع (${outcome.error}).',
          checkedAt: DateTime.now(),
        );
      }
      return;
    }

    await prefs.setInt(lastKnownSeqKey, patch.seq);
    await prefs.setString(installedFileNameKey, fileName);

    if (recovery) {
      // Recovery is completely silent: no pending announcement is stored, so
      // the next cold start runs the patch without a "what's new" dialog.
      await _forgetPending(prefs);
      await _rememberCheck(prefs);
      await _recordRecovery(
        prefs,
        result: 'installed:${patch.seq}',
        succeeded: true,
        keepPending: false,
        lastKnownSeq: patch.seq,
        stagedFilePresent: true,
      );
      state = state.copyWith(
        phase: PatchPhase.pendingRestart,
        error: null,
        seq: patch.seq,
        notes: patch.notes,
        lastKnownSeq: patch.seq,
        patchFilePresent: true,
        result: 'استُعيد التحديث السريع تلقائياً (seq: ${patch.seq}).',
        checkedAt: DateTime.now(),
      );
      return;
    }

    // Installed for the next cold start: remember it so the app can announce it
    // after the restart that runs it.
    await prefs.setInt(pendingSeqKey, patch.seq);
    await prefs.setString(pendingNotesKey, patch.notes ?? '');
    final versionName = patch.baseVersionName;
    if (versionName != null) {
      await prefs.setString(pendingVersionKey, versionName);
    }
    await _rememberCheck(prefs);
    state = state.copyWith(
      phase: PatchPhase.pendingRestart,
      error: null,
      notes: patch.notes,
      lastKnownSeq: patch.seq,
      patchFilePresent: true,
      result: 'نُزِّل التحديث السريع وسيُطبَّق عند إعادة فتح التطبيق.',
      checkedAt: DateTime.now(),
    );
  }

  /// Settles a completed check: idle, with its outcome recorded.
  Future<void> _finish(String result, {bool scheduleNext = true}) async {
    final now = DateTime.now();
    state = state.copyWith(
      phase: PatchPhase.idle,
      error: null,
      result: result,
      checkedAt: now,
      nextCheckAt: scheduleNext ? now.add(cooldown) : null,
    );
  }

  /// The patch file's name on disk. The engine verifies the file's own header,
  /// so the name is only a local identity; the published name is preferred.
  String _fileNameFor(PatchManifest patch) {
    final name = patch.fileName?.trim();
    if (name != null && name.isNotEmpty && !name.contains('/')) return name;
    return '${patch.baseVersionCode}-${patch.seq}.fptc';
  }

  Future<bool?> _checkStagedFile(SharedPreferences prefs) async {
    final name = prefs.getString(installedFileNameKey);
    if (name == null || name.isEmpty) return null;
    try {
      final dir = await ref
          .read(patchDirectoryProvider.future)
          .timeout(_engineTimeout);
      final file = File('${dir.path}/$name');
      return file.existsSync() && file.lengthSync() > 0;
    } on Object {
      return false;
    }
  }

  Future<void> _recordRecovery(
    SharedPreferences prefs, {
    required String result,
    required bool succeeded,
    required bool keepPending,
    int? lastKnownSeq,
    bool? stagedFilePresent,
  }) async {
    final now = DateTime.now();
    final current = _readDiagnostic(prefs);
    final reason = _recoveryReason ?? current.bootReason;
    final next = PatchDiagnostic(
      bootStatus: current.bootStatus,
      bootHealthy: current.bootHealthy,
      bootPatchSeq: current.bootPatchSeq,
      bootMessage: current.bootMessage,
      bootCrashCount: current.bootCrashCount,
      bootRecordedAt: current.bootRecordedAt,
      bootReason: current.bootReason,
      stagedFilePresent: stagedFilePresent ?? current.stagedFilePresent,
      bootSeenAt: current.bootSeenAt,
      lastKnownSeq: lastKnownSeq ?? current.lastKnownSeq,
      recoveryPending: keepPending && !succeeded,
      recoveryReason: reason ?? current.recoveryReason,
      recoveryAt: now,
      recoveryResult: result,
      recoverySucceeded: succeeded,
    );
    await _saveDiagnostic(prefs, next);
    if (succeeded || !keepPending) {
      _recoveryPending = false;
      _recoveryReason = null;
    }
    state = state.copyWith(
      lastRecoveryReason: next.recoveryReason,
      lastRecoveryAt: now,
      lastRecoveryResult: result,
      lastRecoverySucceeded: succeeded,
      lastKnownSeq: next.lastKnownSeq,
      patchFilePresent: next.stagedFilePresent,
    );
  }

  Future<void> _forgetPending(SharedPreferences prefs) async {
    await prefs.remove(pendingSeqKey);
    await prefs.remove(pendingNotesKey);
    await prefs.remove(pendingVersionKey);
  }

  PatchDiagnostic _readDiagnostic(SharedPreferences prefs) {
    final raw = prefs.getString(diagnosticKey);
    if (raw == null || raw.isEmpty) return const PatchDiagnostic();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return PatchDiagnostic.fromJson(decoded);
      }
    } on Object {
      // A corrupted diagnostic must never break startup.
    }
    return const PatchDiagnostic();
  }

  Future<void> _saveDiagnostic(
    SharedPreferences prefs,
    PatchDiagnostic diagnostic,
  ) async {
    await prefs.setString(diagnosticKey, jsonEncode(diagnostic.toJson()));
  }

  Future<void> _rememberCheck(SharedPreferences prefs) async {
    final now = DateTime.now();
    await prefs.setInt(lastCheckKey, now.millisecondsSinceEpoch);
    state = state.copyWith(nextCheckAt: now.add(cooldown));
  }

  bool _isRecent(int? milliseconds, Duration window) {
    if (milliseconds == null) return false;
    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(milliseconds),
    );
    return age >= Duration.zero && age < window;
  }
}
