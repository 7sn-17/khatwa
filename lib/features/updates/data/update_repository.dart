import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/data/mirrored_json.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/domain/android_abi.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

/// Update discovery for the full APK.
///
/// It reads one small `update.json` — the manifest CI writes with every release
/// — through an ordered list of mirrors (jsDelivr → Statically → raw GitHub →
/// GitHub Releases → Supabase: the free mirrors first, because `github.com` is
/// blocked on some networks — see [UpdateMirrors]). The first mirror that
/// answers wins, failures are silent, and only a complete exhaustion of every
/// mirror surfaces, as a single [UpdateFailure].
///
/// A release now publishes one APK per architecture, so the manifest is read
/// **for this device's [abi]**: [UpdateManifest.apkUrl] comes out already
/// pointing at the APK this phone can actually install.
///
/// No GitHub API is used, so a check costs **zero** of the 60 anonymous
/// requests/hour: release asset downloads and CDNs are not rate-limited that
/// way.
class UpdateRepository {
  /// Creates a repository around a client it never closes.
  UpdateRepository(
    http.Client client, {
    AndroidAbi? abi,
    this.mirrors = const UpdateMirrors(),
    this.timeout = const Duration(seconds: 10),
    this.attemptsPerTier = 2,
    this.deadline = const Duration(seconds: 40),
    Future<void> Function(Duration)? delay,
  }) : abi = abi ?? AndroidAbi.current(),
       _fetcher = MirroredJsonFetcher(
         client,
         timeout: timeout,
         attemptsPerTier: attemptsPerTier,
         deadline: deadline,
         delay: delay,
       );

  /// The repository that hosts the releases.
  static const String defaultGithubRepo = UpdateMirrors.defaultGithubRepo;

  /// The architecture this device's APK was built for; drives APK selection.
  final AndroidAbi abi;

  final MirroredJsonFetcher _fetcher;

  /// Where the catalogs are mirrored.
  final UpdateMirrors mirrors;

  /// How long one mirror request may take.
  final Duration timeout;

  /// How many times a transport failure is retried inside a tier.
  final int attemptsPerTier;

  /// How long the whole waterfall may take.
  final Duration deadline;

  /// Runs one check.
  ///
  /// Returns an empty result when every mirror agrees that nothing is
  /// published. Throws [UpdateFailure] only when no mirror could be read.
  Future<UpdateCheckResult> check() async {
    final hit = await _fetcher.fetch(mirrors.forUpdateDocument());
    // Nothing published yet (or the newest release carries no catalog): a
    // successful "up to date", never an error.
    if (hit == null) return const UpdateCheckResult();

    final UpdateManifest manifest;
    try {
      manifest = UpdateManifest.fromJson(hit.document, abi: abi);
    } on Object catch (error) {
      throw UpdateFailure(
        UpdateFailureKind.malformed,
        detail: '${hit.tier}: $error',
      );
    }

    // The catalog was readable, but it advertises no APK this architecture can
    // install (a 32-bit device and a catalog without its build). There is
    // nothing to offer it — and offering the 64-bit APK would be a promise the
    // installer would refuse to keep. Read as "up to date", never as a failure.
    if (manifest.apkUrl.isEmpty) return const UpdateCheckResult();

    final uri = Uri.tryParse(manifest.apkUrl);
    if (uri == null || uri.scheme != 'https') {
      throw UpdateFailure(
        UpdateFailureKind.malformed,
        detail: '${hit.tier}: insecure APK url',
      );
    }

    return UpdateCheckResult(
      check: UpdateCheck(manifest: manifest, source: _sourceFor(hit.tier)),
    );
  }

  static UpdateSource _sourceFor(String tier) => switch (tier) {
    'jsdelivr' => UpdateSource.jsdelivr,
    'raw' => UpdateSource.raw,
    'supabase' => UpdateSource.supabase,
    _ => UpdateSource.github,
  };
}
