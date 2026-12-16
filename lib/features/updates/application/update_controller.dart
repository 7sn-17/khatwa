import 'package:http/http.dart' as http;
import 'package:khatwa/core/config/app_config.dart';
import 'package:khatwa/core/constants/app_constants.dart';
import 'package:khatwa/core/storage/shared_preferences_provider.dart';
import 'package:khatwa/features/updates/application/installed_app.dart';
import 'package:khatwa/features/updates/application/update_state.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/data/update_repository.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:url_launcher/url_launcher.dart';

part 'update_controller.g.dart';

/// The one HTTP client the whole update feature shares.
///
/// **Keep-alive on purpose.** Every update provider is created and dropped as
/// checks come and go; a client that was closed when its last listener went
/// away used to blow up a request that was still in flight with
/// `Bad state: Client is closed`. The process now owns it for the whole app
/// lifetime and Android reclaims the sockets on exit, so it can never be closed
/// mid-request.
@Riverpod(keepAlive: true)
http.Client updateHttpClient(Ref ref) => http.Client();

/// Where the update catalogs are mirrored, from the client-safe `.env`.
@Riverpod(keepAlive: true)
UpdateMirrors updateMirrors(Ref ref) => UpdateMirrors(
  supabaseUrl: AppConfig.supabaseUrl,
  supabaseAnonKey: AppConfig.supabaseAnonKey,
);

/// The CPU architecture this APK was built for.
///
/// Read once from the process itself (`dart:ffi`) and kept alive: it decides
/// which APK the release notes offer (a 32-bit phone must never be sent to the
/// 64-bit build, which Android would refuse to install) and whether an OTA
/// patch is even possible (only the arm64 build is a patch host). A provider so
/// both rules can be exercised for a 64-bit *and* a 32-bit device in tests.
@Riverpod(keepAlive: true)
AndroidAbi androidAbi(Ref ref) => AndroidAbi.current();

/// The update repository: `update.json` through the mirror waterfall.
@Riverpod(keepAlive: true)
UpdateRepository updateRepository(Ref ref) => UpdateRepository(
  ref.watch(updateHttpClientProvider),
  abi: ref.watch(androidAbiProvider),
  mirrors: ref.watch(updateMirrorsProvider),
);

/// Silent update checks, throttled so a cold start never blocks or spams the
/// network. Failures are deliberately soft: the app works fully offline.
///
/// Quota discipline: no GitHub API is used at all, so a check spends none of
/// the 60 anonymous requests/hour — and the waterfall only reaches its later
/// mirrors when the earlier ones fail.
///
/// * [maybeCheck] — cold start and resume — does nothing while the last
///   **successful** check is younger than [cooldown];
/// * a failed background check leaves the timestamp untouched, so the next
///   resume tries again instead of the app going quiet for an hour;
/// * a manual [check] bypasses the cooldown and reports failures honestly.
@riverpod
class UpdateController extends _$UpdateController {
  static const String lastCheckKey = 'update_last_check_ms';

  /// Background checks are gated on this; a manual check bypasses it.
  static const Duration cooldown = Duration(minutes: 60);

  Future<void>? _inFlight;

  @override
  UpdateState build() => const UpdateState();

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

  /// Opens the release channel, where the same APK is posted.
  ///
  /// The door that is always open: `github.com` is blocked on some networks, so
  /// the member gets a way to the app that does not depend on the install
  /// dialog's own link working (owner, 2026-12-16d).
  Future<bool> openTelegramChannel() => launchUrl(
    Uri.parse(AppConstants.telegramChannelUrl),
    mode: LaunchMode.externalApplication,
  );

  Future<void> _runCheck({required bool force}) async {
    final previous = state;
    final requestId = force ? previous.requestId + 1 : previous.requestId;
    state = previous.copyWith(
      status: UpdateStatus.checking,
      error: null,
      errorKind: null,
      requestId: requestId,
    );

    try {
      final result = await ref.read(updateRepositoryProvider).check();
      final now = DateTime.now();
      final installed = await ref.read(installedVersionProvider.future);

      // No release at all and a release that is not newer both mean the same
      // thing to the user: up to date.
      final found = result.check;
      if (found == null || !found.manifest.isNewerThan(installed)) {
        state = UpdateState(
          status: UpdateStatus.upToDate,
          lastChecked: now,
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
        requestId: requestId,
      );
      await _rememberCheck(now);
    } on UpdateFailure catch (failure) {
      state = force
          // Honest failure: never claim "up to date" when the check did not
          // run. The user sees one sentence, not the mirrors that were tried.
          ? previous.copyWith(
              status: UpdateStatus.failed,
              error: failure.detail,
              errorKind: failure.kind,
            )
          // Background: restore the previous state untouched. No error, no
          // timestamp, so the next resume retries.
          : previous;
    } on Object catch (error) {
      state = force
          ? previous.copyWith(
              status: UpdateStatus.failed,
              error: '$error',
              errorKind: UpdateFailureKind.unknown,
            )
          : previous;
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
