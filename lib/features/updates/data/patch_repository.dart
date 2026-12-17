import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/data/mirrored_json.dart';
import 'package:khatwa/features/updates/data/update_mirrors.dart';
import 'package:khatwa/features/updates/domain/patch_manifest.dart';
import 'package:khatwa/features/updates/domain/update_failure.dart';

/// Discovers OTA patches from the fixed `patch.json` catalog that CI keeps on
/// the `patches` GitHub release.
///
/// The catalog is read through the same ordered mirror list as the full-APK
/// manifest (jsDelivr → Statically → raw GitHub → GitHub Releases → Supabase),
/// so a blocked or rate-limited GitHub still delivers hotfixes. The patch
/// **file** itself stays on GitHub Releases — it is far too heavy for a
/// free-tier mirror.
class PatchRepository {
  /// Creates a repository around a client it never closes.
  PatchRepository(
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

  /// Where the catalog lives on the primary mirror. The release tag and asset
  /// name are fixed, so this URL never changes.
  static const String defaultCatalogUrl =
      'https://github.com/${UpdateMirrors.defaultGithubRepo}/releases/download/'
      'patches/${UpdateMirrors.patchDocument}';

  final MirroredJsonFetcher _fetcher;

  /// Where the catalog is mirrored.
  final UpdateMirrors mirrors;

  /// How long one mirror request may take.
  final Duration timeout;

  /// How many times a transport failure is retried inside a tier.
  final int attemptsPerTier;

  /// How long the whole waterfall may take.
  final Duration deadline;

  /// The mirror that answered last; diagnostics only.
  String? lastTier;

  /// Whether every mirror honestly answered "no catalog yet".
  bool lastMissing = false;

  /// The failure of the last [fetch], when every mirror failed.
  UpdateFailure? lastFailure;

  /// The primary mirror's URL, shown by the Profile diagnostics card.
  String get catalogUrl => defaultCatalogUrl;

  /// Fetches the current catalog.
  ///
  /// Returns [PatchCatalog.empty] when no catalog is published yet; throws
  /// [UpdateFailure] only when no mirror could be read.
  Future<PatchCatalog> fetch() async {
    lastTier = null;
    lastMissing = false;
    lastFailure = null;

    final MirrorHit? hit;
    try {
      hit = await _fetcher.fetch(mirrors.forPatchDocument());
    } on UpdateFailure catch (failure) {
      lastFailure = failure;
      rethrow;
    }

    if (hit == null) {
      lastMissing = true;
      return PatchCatalog.empty;
    }
    lastTier = hit.tier;
    return PatchCatalog.fromJson(hit.document);
  }
}
