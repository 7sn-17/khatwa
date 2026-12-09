import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/data/mirrored_json.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

/// Update discovery for the full APK.
///
/// It reads one small `update.json` — the manifest CI writes with every release
/// — through an ordered list of mirrors (GitHub Releases → jsDelivr → raw
/// GitHub → Supabase). The first mirror that answers wins, failures are
/// silent, and only a complete exhaustion of every mirror surfaces, as a single
/// [UpdateFailure].
///
/// No GitHub API is used, so a check costs **zero** of the 60 anonymous
/// requests/hour: release asset downloads and CDNs are not rate-limited that
/// way.
class UpdateRepository {
  /// Creates a repository around a client it never closes.
  UpdateRepository(
    http.Client client, {
    this.mirrors = const UpdateMirrors(),
    this.timeout = const Duration(seconds: 10),
    this.attemptsPerTier = 2,
    this.deadline = const Duration(seconds: 40),
    Future<void> Function(Duration)? delay,
  }) : _fetcher = MirroredJsonFetcher(
         client,
         timeout: timeout,
         attemptsPerTier: attemptsPerTier,
         deadline: deadline,
         delay: delay,
       );

  /// The repository that hosts the releases.
  static const String defaultGithubRepo = UpdateMirrors.defaultGithubRepo;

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
      manifest = UpdateManifest.fromJson(hit.document);
    } on Object catch (error) {
      throw UpdateFailure(
        UpdateFailureKind.malformed,
        detail: '${hit.tier}: $error',
      );
    }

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
