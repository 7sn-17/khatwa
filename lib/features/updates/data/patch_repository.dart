import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/domain/patch_manifest.dart';

/// Discovers OTA patches from the fixed `patch.json` asset that CI keeps on the
/// `patches` GitHub release.
///
/// A fixed URL is deliberate: it costs **no** GitHub API quota (the release API
/// is rate-limited to 60 requests/hour per IP), and a missing release — the
/// state before the first patch is ever published — answers `404`, which simply
/// means "no patch". Anything else fails soft at the caller.
class PatchRepository {
  /// Creates a repository.
  PatchRepository(
    this._client, {
    this.catalogUrl = defaultCatalogUrl,
    this.timeout = const Duration(seconds: 12),
  });

  /// Where CI publishes the patch catalog. The release tag and asset name are
  /// fixed, so the URL never changes.
  static const String defaultCatalogUrl =
      'https://github.com/7sn-17/khatwa/releases/download/patches/patch.json';

  final http.Client _client;
  final String catalogUrl;
  final Duration timeout;

  /// The HTTP status of the last [fetch] (`0` when the request never got an
  /// answer). Diagnostics only.
  int? lastStatus;

  /// The transport error of the last [fetch], when there was one.
  String? lastError;

  /// Fetches the current catalog, or [PatchCatalog.empty] when none is
  /// published yet.
  Future<PatchCatalog> fetch() async {
    final uri = Uri.parse(catalogUrl);
    final http.Response response;
    try {
      response = await _client
          .get(
            uri,
            headers: const <String, String>{
              'Accept': 'application/json',
              'User-Agent': 'Khatwa-Android',
            },
          )
          .timeout(timeout);
    } on Object catch (error) {
      lastStatus = 0;
      lastError = '$error';
      rethrow;
    }

    lastStatus = response.statusCode;
    lastError = null;

    // 404 (no `patches` release / no catalog yet) is a normal, empty answer.
    if (response.statusCode == 404) return PatchCatalog.empty;
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw PatchException(
        'HTTP ${response.statusCode} from the patch catalog',
      );
    }
    // Decode as explicit UTF-8: `response.body` falls back to Latin-1 when no
    // charset is declared, which would corrupt the Arabic patch notes.
    return PatchCatalog.fromJson(jsonDecode(utf8.decode(response.bodyBytes)));
  }
}
