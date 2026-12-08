import 'dart:async';
import 'dart:io';

import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/patch_engine.dart';
import 'package:khatwa/features/updates/application/patch_state.dart';
import 'package:khatwa/features/updates/application/update_controller.dart';
import 'package:khatwa/features/updates/application/whats_new.dart';
import 'package:khatwa/features/updates/data/patch_downloader.dart';
import 'package:khatwa/features/updates/data/patch_repository.dart';
import 'package:khatwa/features/updates/domain/patch_manifest.dart';
import 'package:path_provider/path_provider.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'patch_controller.g.dart';

/// The patch repository, sharing the update HTTP client.
@riverpod
PatchRepository patchRepository(Ref ref) =>
    PatchRepository(ref.watch(updateHttpClientProvider));

/// The resumable patch downloader, sharing the update HTTP client.
@riverpod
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
/// Failure is always soft: a patch never blocks the app and never shows a
/// blocking error. The native engine owns rollback — a patch that fails to boot
/// is turned off and blacklisted, and the built-in code runs again.
@riverpod
class PatchController extends _$PatchController {
  /// Timestamp of the last successful check (throttles the catalog fetch).
  static const String lastCheckKey = 'patch_last_check_ms';

  /// The `seq` we installed and have not announced yet.
  static const String pendingSeqKey = 'patch_pending_seq';

  /// The notes of the pending patch, shown after the restart.
  static const String pendingNotesKey = 'patch_pending_notes';

  /// The pending patch's base marketing version.
  static const String pendingVersionKey = 'patch_pending_version';

  /// The highest `seq` already announced by the "what's new" dialog.
  static const String announcedSeqKey = 'patch_announced_seq';

  /// Set on the very first launch, so a fresh install is never announced.
  static const String launchedKey = 'app_has_launched';

  /// Background patch checks are gated on this.
  static const Duration cooldown = Duration(minutes: 60);

  Future<void>? _inFlight;
  bool _cancelled = false;

  @override
  PatchState build() => const PatchState();

  /// The first thing the app does on each cold start: arms the engine, decides
  /// whether a just-applied patch needs announcing, and returns what to show.
  ///
  /// This also plants the "first launch" marker, so the announcement rules can
  /// refuse to announce anything on a fresh install.
  Future<WhatsNew?> boot() async {
    final prefs = ref.read(sharedPreferencesProvider);
    final engine = ref.read(patchEngineProvider);

    final available = await engine.isAvailable();
    state = state.copyWith(supported: available);

    final hasLaunched = prefs.getBool(launchedKey) ?? false;
    if (!hasLaunched) await prefs.setBool(launchedKey, true);

    final boot = available
        ? await engine.lastBoot()
        : const PatchBootReport(status: 'none');

    // A patch that failed to start (rolled back / blacklisted, or dropped by an
    // upgrade) is not news: forget it so it is never announced later.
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

  /// Runs the background patch flow unless one succeeded within [cooldown].
  Future<void> maybeApply() async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (_isRecent(prefs.getInt(lastCheckKey), cooldown)) return;
    await apply();
  }

  /// Runs the patch flow now. A call that lands mid-run joins the running one.
  Future<void> apply() async {
    final running = _inFlight;
    if (running != null) {
      await running;
      return;
    }
    final run = _run();
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) _inFlight = null;
    }
  }

  /// Asks a running download to stop (used when the app goes to background).
  void cancel() => _cancelled = true;

  Future<void> _run() async {
    _cancelled = false;
    final prefs = ref.read(sharedPreferencesProvider);
    final engine = ref.read(patchEngineProvider);

    final available = await engine.isAvailable();
    state = state.copyWith(supported: available);
    if (!available) return;

    // Coordination rule: a newer full release supersedes any patch of the
    // current build, so if one is being offered we do not patch behind it.
    if (ref.read(updateControllerProvider).hasUpdate) {
      await _rememberCheck(prefs);
      return;
    }

    state = state.copyWith(phase: PatchPhase.checking, error: null);
    try {
      final installed = await ref.read(installedVersionProvider.future);
      if (installed.build <= 0) {
        state = state.copyWith(phase: PatchPhase.idle);
        return;
      }

      final catalog = await ref.read(patchRepositoryProvider).fetch();
      final accepted = await engine.acceptedSeq();
      final patch = catalog.candidateFor(
        installedVersionCode: installed.build,
        acceptedSeq: accepted,
      );
      if (patch == null) {
        await _rememberCheck(prefs);
        state = state.copyWith(phase: PatchPhase.idle, error: null);
        return;
      }

      await _downloadAndInstall(patch);
    } on Object catch (error) {
      // Leave the timestamp untouched so the next resume retries.
      state = state.copyWith(phase: PatchPhase.failed, error: '$error');
    }
  }

  Future<void> _downloadAndInstall(PatchManifest patch) async {
    final engine = ref.read(patchEngineProvider);
    final directory = await ref.read(patchDirectoryProvider.future);
    final file = File('${directory.path}/${_fileNameFor(patch)}');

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
            // Repaint at most every ~2%, so a fast link does not thrash the UI.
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

    state = state.copyWith(phase: PatchPhase.applying);
    final outcome = await engine.applyFile(file.path);
    final prefs = ref.read(sharedPreferencesProvider);

    if (!outcome.ok) {
      await _rememberCheck(prefs);
      state = state.copyWith(phase: PatchPhase.failed, error: outcome.error);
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
    );
  }

  /// The patch file's name on disk. The engine verifies the file's own header,
  /// so the name is only a local identity; the published name is preferred.
  String _fileNameFor(PatchManifest patch) {
    final name = patch.fileName?.trim();
    if (name != null && name.isNotEmpty && !name.contains('/')) return name;
    return '${patch.baseVersionCode}-${patch.seq}.fptc';
  }

  Future<void> _forgetPending(SharedPreferences prefs) async {
    await prefs.remove(pendingSeqKey);
    await prefs.remove(pendingNotesKey);
    await prefs.remove(pendingVersionKey);
  }

  Future<void> _rememberCheck(SharedPreferences prefs) async {
    await prefs.setInt(lastCheckKey, DateTime.now().millisecondsSinceEpoch);
  }

  bool _isRecent(int? milliseconds, Duration window) {
    if (milliseconds == null) return false;
    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(milliseconds),
    );
    return age >= Duration.zero && age < window;
  }
}
