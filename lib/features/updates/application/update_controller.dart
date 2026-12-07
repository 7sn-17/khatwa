import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/data/update_repository.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'update_controller.g.dart';

/// The shared HTTP client used for update checks.
@riverpod
http.Client updateHttpClient(Ref ref) {
  final client = http.Client();
  ref.onDispose(client.close);
  return client;
}

/// The update repository, pointed at this app's GitHub releases.
@riverpod
UpdateRepository updateRepository(Ref ref) =>
    UpdateRepository(ref.watch(updateHttpClientProvider));

/// Silent update checks, throttled so a cold start never blocks or spams the
/// network. Failures are deliberately soft: the app works fully offline.
///
/// Quota discipline (GitHub allows 60 anonymous requests per hour per IP):
///
/// * [maybeCheck] — cold start and resume — does nothing while the last
///   **successful** check is younger than [cooldown];
/// * a failed background check leaves the timestamp untouched, so the next
///   resume tries again instead of the app going quiet for an hour;
/// * the repository turns the request conditional with the stored ETag, so an
///   unchanged release list costs no quota.
@riverpod
class UpdateController extends _$UpdateController {
  static const String lastCheckKey = 'update_last_check_ms';
  static const String etagKey = 'update_etag';
  static const String skippedKey = 'update_skipped_version_code';

  /// Background checks are gated on this; a manual check bypasses it.
  static const Duration cooldown = Duration(minutes: 60);

  Future<void>? _inFlight;

  @override
  UpdateState build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return UpdateState(skippedVersionCode: prefs.getInt(skippedKey));
  }

  /// Runs a background check unless one succeeded within [cooldown].
  Future<void> maybeCheck() async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (_isRecent(prefs.getInt(lastCheckKey), cooldown)) return;
    await check();
  }

  /// Runs a check. [force] marks a manual check: it bypasses the cooldown, is
  /// allowed to re-open the dialog, and reports failures instead of staying
  /// silent. A manual tap that lands mid-check joins it.
  Future<void> check({bool force = false}) async {
    final running = _inFlight;
    if (running != null) {
      await running;
      return;
    }

    final run = _runCheck(force: force);
    _inFlight = run;
    try {
      await run;
    } finally {
      if (identical(_inFlight, run)) _inFlight = null;
    }
  }

  /// Remembers that the user skipped the current release.
  Future<void> skip() async {
    final manifest = state.manifest;
    if (manifest == null) return;
    // A release without a build number (raw Atom fallback) cannot be skipped
    // safely: the code would hide every later build too.
    final code = manifest.versionCode > 0 ? manifest.versionCode : 0;
    if (code > 0) {
      await ref.read(sharedPreferencesProvider).setInt(skippedKey, code);
    }
    state = state.copyWith(
      status: UpdateStatus.upToDate,
      manifest: null,
      error: null,
      skippedVersionCode: code > 0 ? code : null,
    );
  }

  /// Opens the APK in the browser. Android handles the install confirmation;
  /// silent install would need REQUEST_INSTALL_PACKAGES and is intentionally
  /// avoided for a side-loaded app.
  Future<bool> openDownload(UpdateManifest manifest) {
    final uri = Uri.tryParse(manifest.apkUrl);
    if (uri == null || uri.scheme != 'https') {
      return Future<bool>.syncValue(false);
    }
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _runCheck({required bool force}) async {
    final previous = state;
    final requestId = force ? previous.requestId + 1 : previous.requestId;
    state = previous.copyWith(
      status: UpdateStatus.checking,
      error: null,
      requestId: requestId,
    );

    final prefs = ref.read(sharedPreferencesProvider);
    try {
      final etag = prefs.getString(etagKey);
      final result = await ref.read(updateRepositoryProvider).check(etag: etag);

      // Only a real 2xx/304 answer carries an ETag; the Atom fallback does not,
      // so it never replaces the cached validator.
      final nextEtag = result.etag;
      if (nextEtag != null && nextEtag.isNotEmpty && nextEtag != etag) {
        await prefs.setString(etagKey, nextEtag);
      }

      final now = DateTime.now();
      final installed = await ref.read(installedVersionProvider.future);

      // No manifest (nothing published, or 304) and a release that is not newer
      // both mean the same thing to the user: up to date.
      final found = result.check;
      if (found == null || !found.manifest.isNewerThan(installed)) {
        state = UpdateState(
          status: UpdateStatus.upToDate,
          lastChecked: now,
          skippedVersionCode: previous.skippedVersionCode,
          requestId: requestId,
        );
        await _rememberCheck(now);
        return;
      }

      if (!force &&
          found.manifest.versionCode > 0 &&
          previous.skippedVersionCode == found.manifest.versionCode) {
        state = UpdateState(
          status: UpdateStatus.upToDate,
          lastChecked: now,
          skippedVersionCode: previous.skippedVersionCode,
          requestId: requestId,
        );
        await _rememberCheck(now);
        return;
      }

      state = UpdateState(
        status: UpdateStatus.available,
        manifest: found.manifest,
        source: found.source,
        lastChecked: now,
        skippedVersionCode: previous.skippedVersionCode,
        requestId: requestId,
      );
      await _rememberCheck(now);
    } on Object catch (error) {
      if (force) {
        // Honest failure: never claim "up to date" when the check did not run.
        state = previous.copyWith(
          status: UpdateStatus.failed,
          error: error.toString(),
        );
      } else {
        // Background: restore the previous state untouched. No error, no
        // timestamp, so the next resume retries.
        state = previous;
      }
    }
  }

  Future<void> _rememberCheck(DateTime at) => ref
      .read(sharedPreferencesProvider)
      .setInt(lastCheckKey, at.millisecondsSinceEpoch);

  bool _isRecent(int? milliseconds, Duration window) {
    if (milliseconds == null) return false;
    final age = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(milliseconds),
    );
    return age >= Duration.zero && age < window;
  }
}
