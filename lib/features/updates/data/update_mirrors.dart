import 'package:khatwa/features/updates/data/mirrored_json.dart';

/// Builds the ordered mirror list for the two small update catalogs.
///
/// Only **catalogs** are mirrored. The heavy binaries (the 26 MB APK and the
/// ~3.5 MB `.fptc` patch) stay on GitHub Releases: Supabase's free-tier egress
/// is 5 GB/month and jsDelivr cannot serve release assets, so copying them
/// anywhere else would either drain the quota or simply not work.
///
/// Order, most authoritative first:
///
/// 1. **GitHub Releases** — the asset CI publishes with the release (or the
///    rolling `patches` release). The source of truth.
/// 2. **jsDelivr** — a global CDN reading the copy committed at `updates/`.
///    Keeps working when `github.com` (but not `githubusercontent.com`) is
///    blocked or rate-limited.
/// 3. **raw.githubusercontent.com** — the same committed copy, straight from
///    GitHub's static host.
/// 4. **Supabase** — a tiny `app_catalogs` row, the last resort when GitHub is
///    unreachable altogether. Never holds a binary.
class UpdateMirrors {
  /// Creates a mirror list.
  const UpdateMirrors({
    this.githubRepo = defaultGithubRepo,
    this.branch = defaultBranch,
    this.supabaseUrl = '',
    this.supabaseAnonKey = '',
  });

  /// The repository that hosts the releases.
  static const String defaultGithubRepo = '7sn-17/khatwa';

  /// The branch the catalogs are mirrored on.
  static const String defaultBranch = 'main';

  /// Where the committed catalog copies live in the repository.
  static const String directory = 'updates';

  /// The GitHub repository (`owner/name`).
  final String githubRepo;

  /// The branch the mirrored copies are committed to.
  final String branch;

  /// The Supabase project URL; empty disables the last tier.
  final String supabaseUrl;

  /// The Supabase publishable (anon) key; empty disables the last tier.
  final String supabaseAnonKey;

  /// The catalog that describes the newest full release.
  static const String updateDocument = 'update.json';

  /// The catalog that describes the published OTA patches.
  static const String patchDocument = 'patch.json';

  /// The four mirrors for `update.json`, in order.
  List<MirrorTier> forUpdateDocument() => _tiers(
    const UpdateDocument(
      name: updateDocument,
      kind: 'update',
      releasePath: 'releases/latest/download/$updateDocument',
    ),
  );

  /// The four mirrors for `patch.json`, in order.
  List<MirrorTier> forPatchDocument() => _tiers(
    const UpdateDocument(
      name: patchDocument,
      kind: 'patch',
      releasePath: 'releases/download/patches/$patchDocument',
    ),
  );

  List<MirrorTier> _tiers(UpdateDocument document) {
    final repo = githubRepo;
    final tiers = <MirrorTier>[
      MirrorTier(
        name: 'github',
        uri: Uri.parse('https://github.com/$repo/${document.releasePath}'),
      ),
      MirrorTier(
        name: 'jsdelivr',
        uri: Uri.parse(
          'https://cdn.jsdelivr.net/gh/$repo@$branch/'
          '${UpdateMirrors.directory}/${document.name}',
        ),
      ),
      MirrorTier(
        name: 'raw',
        uri: Uri.parse(
          'https://raw.githubusercontent.com/$repo/$branch/'
          '${UpdateMirrors.directory}/${document.name}',
        ),
      ),
    ];

    final base = supabaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    final key = supabaseAnonKey.trim();
    if (base.isNotEmpty && key.isNotEmpty) {
      tiers.add(
        MirrorTier(
          name: 'supabase',
          uri: Uri.parse('$base/rest/v1/app_catalogs').replace(
            queryParameters: <String, String>{
              'select': 'payload',
              'kind': 'eq.${document.kind}',
              'limit': '1',
            },
          ),
          headers: <String, String>{
            'apikey': key,
            'Authorization': 'Bearer $key',
          },
          transform: _supabasePayload,
        ),
      );
    }
    return tiers;
  }

  /// `app_catalogs` answers with `[{"payload": {…}}]`; the document is inside.
  static Map<String, dynamic>? _supabasePayload(Object? decoded) {
    if (decoded is! List<Object?> || decoded.isEmpty) return null;
    final row = decoded.first;
    if (row is! Map<Object?, Object?>) return null;
    final payload = row['payload'];
    return payload is Map<String, dynamic> ? payload : null;
  }
}

/// One catalog: its file name, its Supabase `kind`, and where GitHub serves it.
class UpdateDocument {
  /// Creates a document description.
  const UpdateDocument({
    required this.name,
    required this.kind,
    required this.releasePath,
  });

  /// The file name (`update.json` / `patch.json`).
  final String name;

  /// The `app_catalogs.kind` value.
  final String kind;

  /// The path after `https://github.com/<repo>/`.
  final String releasePath;
}
