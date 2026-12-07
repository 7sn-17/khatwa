import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:khatwa/features/updates/domain/update_manifest.dart';

/// Update discovery in a strict waterfall:
///
/// 1. **GitHub Releases API** — conditional (`If-None-Match`), so an unchanged
///    release list costs no quota. GitHub allows 60 anonymous requests per hour
///    per IP, so the controller's 60-minute cooldown and this ETag keep a
///    background check from ever burning it.
/// 2. **GitHub Atom feed** — a static file on github.com, used only when the
///    API itself fails (typically `403` rate limiting). It has no asset list,
///    so the APK URL is reconstructed from the tag.
///
/// A source that answers "no release" is a success, not a failure: the caller
/// must be able to tell "nothing new" from "could not check", and only the
/// latter may surface as an error.
class UpdateRepository {
  /// Creates a repository.
  UpdateRepository(
    this._client, {
    String githubRepo = defaultGithubRepo,
    String apkAssetName = defaultApkAssetName,
    Duration timeout = const Duration(seconds: 8),
  }) : _githubRepo = githubRepo,
       _apkAssetName = apkAssetName,
       _timeout = timeout;

  /// The GitHub repository that hosts the APK releases.
  static const String defaultGithubRepo = '7sn-17/khatwa';

  /// The asset name CI publishes for every release; the Atom fallback has no
  /// asset list, so it reconstructs the download URL from the tag.
  static const String defaultApkAssetName = 'Khatwa.apk';

  final http.Client _client;
  final String _githubRepo;
  final String _apkAssetName;
  final Duration _timeout;

  /// Runs one check. [etag] is the ETag stored by the previous successful
  /// GitHub response; pass it to make the request conditional.
  ///
  /// Throws [UpdateException] only when **every** source failed. "No release
  /// exists" and "304 Not Modified" are successes and return a result with no
  /// manifest — the caller must not report those as errors.
  Future<UpdateCheckResult> check({String? etag}) async {
    final problems = <String>[];
    var nextEtag = etag;

    // 1. GitHub API.
    try {
      final outcome = await _fromGitHubApi(etag: etag);
      nextEtag = outcome.etag ?? etag;
      if (outcome.manifest != null) {
        return UpdateCheckResult(
          check: UpdateCheck(
            manifest: outcome.manifest!,
            source: UpdateSource.github,
          ),
          etag: nextEtag,
        );
      }
      return UpdateCheckResult(
        etag: nextEtag,
        notModified: outcome.notModified,
      );
    } catch (apiError) {
      problems.add('github api: $apiError');

      // 2. The static feed. No asset list and no quota, but it names the
      // newest tag, which is all the installer needs.
      try {
        final manifest = await _fromAtom();
        if (manifest != null) {
          return UpdateCheckResult(
            check: UpdateCheck(manifest: manifest, source: UpdateSource.atom),
            etag: nextEtag,
          );
        }
        problems.add('github atom: no release entry');
      } catch (atomError) {
        problems.add('github atom: $atomError');
      }
    }

    throw UpdateException(problems.join(' · '));
  }

  Future<_GithubOutcome> _fromGitHubApi({String? etag}) async {
    final uri = Uri.parse('https://api.github.com/repos/$_githubRepo/releases')
        .replace(queryParameters: const <String, String>{'per_page': '10'});

    final response = await _get(
      uri,
      headers: <String, String>{
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        // GitHub requires a User-Agent; a stable one avoids anonymous 403s.
        'User-Agent': 'Khatwa-Android',
        if (etag != null && etag.isNotEmpty) 'If-None-Match': etag,
      },
    );
    final responseEtag = _header(response, 'etag') ?? etag;

    if (response.statusCode == 304) {
      return _GithubOutcome(notModified: true, etag: responseEtag);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw UpdateException('HTTP ${response.statusCode} from ${uri.host}');
    }

    final decoded = _decodeJson(response);

    UpdateManifest? best;
    for (final release in listOfMaps(decoded)) {
      if (release['draft'] == true) continue;

      String? apkUrl;
      String? manifestUrl;
      for (final asset in listOfMaps(release['assets'])) {
        final Object? name = asset['name'];
        final Object? url = asset['browser_download_url'] ?? asset['url'];
        if (name is! String || url is! String) continue;
        if (name == 'update.json') manifestUrl = url;
        if (name.endsWith('.apk') && name.contains('arm64-v8a')) {
          apkUrl = url;
        } else if (name.endsWith('.apk')) {
          apkUrl ??= url;
        }
      }
      if (apkUrl == null && manifestUrl == null) continue;

      UpdateManifest? candidate;
      if (manifestUrl != null && Uri.tryParse(manifestUrl)?.scheme == 'https') {
        try {
          final raw = await _getJson(Uri.parse(manifestUrl));
          if (raw is Map<String, dynamic>) {
            candidate = UpdateManifest.fromJson(
              raw,
              fallbackApkUrl: apkUrl,
              fallbackPageUrl: release['html_url'] as String?,
            );
          }
        } catch (_) {
          // A missing/broken manifest must not hide the release; fall back to
          // the tag + APK asset below.
        }
      }
      candidate ??= UpdateManifest.fromGitHubRelease(
        release,
        updateManifestApkUrl: apkUrl,
      );

      if (candidate.apkUrl.isEmpty) continue;
      _requireHttps(candidate.apkUrl, 'GitHub');

      final candidateVersion = candidate.version;
      if (candidateVersion == null) continue;
      final bestVersion = best?.version;
      if (bestVersion == null ||
          candidateVersion.withoutBuild.compareTo(bestVersion.withoutBuild) >
              0) {
        best = candidate;
      }
    }

    return _GithubOutcome(manifest: best, etag: responseEtag);
  }

  /// `https://github.com/<repo>/releases.atom` is a static file, not an API
  /// endpoint, so it keeps working when the API returns `403` (rate limiting).
  Future<UpdateManifest?> _fromAtom() async {
    final uri = Uri.parse('https://github.com/$_githubRepo/releases.atom');
    final response = await _get(
      uri,
      headers: const <String, String>{
        'Accept': 'application/atom+xml, application/xml;q=0.9',
        'User-Agent': 'Khatwa-Android',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw UpdateException('HTTP ${response.statusCode} from ${uri.host}');
    }
    return _parseAtom(utf8.decode(response.bodyBytes));
  }

  UpdateManifest? _parseAtom(String xml) {
    // Entries are newest-first. Only the first one with a parseable tag
    // matters.
    for (final entry in _atomEntry.allMatches(xml)) {
      final body = entry.group(1) ?? '';
      final title = _unescape(_atomTitle.firstMatch(body)?.group(1) ?? '')
          .trim();
      final pageUrl = _atomLink.firstMatch(body)?.group(1);

      // The tag in the release URL is authoritative (`v0.1.0`); the title
      // is the fallback. The `v` must stay in the download URL: GitHub asset
      // paths are built from the tag exactly as pushed.
      var tag = title;
      final page = pageUrl == null ? null : Uri.tryParse(pageUrl);
      final segments = page?.pathSegments ?? const <String>[];
      if (segments.length >= 2 && segments[segments.length - 2] == 'tag') {
        tag = segments.last;
      }

      if (AppVersion.tryParse(tag) == null) continue;

      final updated = _atomUpdated.firstMatch(body)?.group(1);

      return UpdateManifest(
        // Displayed version drops the `v`, like every other manifest source.
        versionName: tag.replaceFirst(RegExp('^v'), ''),
        // The feed has no Android build number; the semantic version decides.
        versionCode: 0,
        apkUrl:
            'https://github.com/$_githubRepo/releases/download/'
            '$tag/$_apkAssetName',
        pageUrl: pageUrl,
        publishedAt: updated == null ? null : DateTime.tryParse(updated),
      );
    }
    return null;
  }

  Future<http.Response> _get(Uri uri, {Map<String, String>? headers}) {
    return _client.get(uri, headers: headers).timeout(_timeout);
  }

  Future<Object?> _getJson(Uri uri, {Map<String, String>? headers}) async {
    final response = await _get(uri, headers: headers);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw UpdateException('HTTP ${response.statusCode} from ${uri.host}');
    }
    return _decodeJson(response);
  }

  /// Decode explicitly as UTF-8: `response.body` decodes per the response's
  /// charset and defaults to Latin-1 when none is declared, which corrupts
  /// Arabic (and any non-ASCII) release notes into mojibake.
  static Object? _decodeJson(http.Response response) =>
      jsonDecode(utf8.decode(response.bodyBytes));

  static String? _header(http.Response response, String name) {
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == name) return entry.value;
    }
    return null;
  }

  static final RegExp _atomEntry = RegExp(
    r'<entry\b[^>]*>([\s\S]*?)</entry>',
    caseSensitive: false,
  );
  static final RegExp _atomTitle = RegExp(
    r'<title\b[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  );
  static final RegExp _atomLink = RegExp(
    r'<link\b[^>]*\brel="alternate"[^>]*\bhref="([^"]+)"',
    caseSensitive: false,
  );
  static final RegExp _atomUpdated = RegExp(
    r'<updated\b[^>]*>([\s\S]*?)</updated>',
    caseSensitive: false,
  );

  static String _unescape(String value) => value
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'");

  static void _requireHttps(String url, String source) {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') {
      throw UpdateException('$source returned an insecure APK url');
    }
  }
}

class _GithubOutcome {
  const _GithubOutcome({this.manifest, this.etag, this.notModified = false});

  final UpdateManifest? manifest;
  final String? etag;
  final bool notModified;
}
