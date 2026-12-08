/// OTA patch (hotfix) models for the unified update system.
///
/// Pure Dart: selection and ordering are unit-tested without Flutter, network
/// or Android. A patch is only ever offered for the exact host build it was
/// made for ([PatchManifest.baseVersionCode] == the installed Android
/// `versionCode`), and only when its sequence is newer than the highest
/// sequence this device has already accepted — the same rules the native
/// engine enforces, applied early so nothing pointless is downloaded.
library;

/// Raised when the patch catalog cannot be read.
class PatchException implements Exception {
  /// Creates a [PatchException] with a human-readable [message].
  const PatchException(this.message);

  /// What went wrong.
  final String message;

  @override
  String toString() => 'PatchException: $message';
}

/// One published OTA patch for a specific host build.
class PatchManifest {
  /// Creates a patch manifest.
  const PatchManifest({
    required this.baseVersionCode,
    required this.seq,
    required this.url,
    this.baseVersionName,
    this.fileName,
    this.size,
    this.sha256,
    this.notes,
    this.pageUrl,
    this.publishedAt,
    this.mandatory = false,
  });

  /// Parses one catalog entry.
  ///
  /// [fallbackBaseVersionCode] is the map key the entry was stored under, used
  /// when the entry itself omits the build number.
  factory PatchManifest.fromJson(
    Map<String, dynamic> json, {
    int? fallbackBaseVersionCode,
  }) {
    final seq = _firstInt(json, const ['seq', 'sequence', 'version']) ?? 0;
    final url =
        _firstString(json, const ['url', 'fileUrl', 'downloadUrl']) ?? '';
    final base =
        _firstInt(json, const [
          'baseVersionCode',
          'base_version_code',
          'hostVersionCode',
          'versionCode',
        ]) ??
        fallbackBaseVersionCode ??
        0;
    if (seq <= 0 || url.isEmpty || base <= 0) {
      throw const PatchException('patch entry needs a seq, url and build');
    }

    final published = _firstString(json, const ['publishedAt', 'published_at']);
    return PatchManifest(
      baseVersionCode: base,
      seq: seq,
      url: url,
      baseVersionName: _firstString(json, const [
        'baseVersionName',
        'base_version_name',
      ]),
      fileName: _firstString(json, const ['fileName', 'file', 'file_name']),
      size: _firstInt(json, const ['size', 'bytes']),
      sha256: _firstString(json, const ['sha256', 'checksum']),
      notes: _firstString(json, const [
        'notes',
        'notes_ar',
        'releaseNotes',
        'release_notes',
      ]),
      pageUrl: _firstString(json, const ['pageUrl', 'page_url']),
      publishedAt: published == null ? null : DateTime.tryParse(published),
      mandatory: _firstBool(json, const ['mandatory', 'force']) ?? false,
    );
  }

  /// The Android `versionCode` of the host build this patch updates.
  final int baseVersionCode;

  /// The patch sequence; a device installs only files numbered above the
  /// highest it has accepted.
  final int seq;

  /// Direct HTTPS link to the `.fptc` patch file.
  final String url;

  /// The host build's marketing version, for display only.
  final String? baseVersionName;

  /// The patch file name (`<versionCode>-arm64-v8a.fptc`).
  final String? fileName;

  /// The file size in bytes, when the catalog recorded it.
  final int? size;

  /// The SHA-256 of the patch file, for auditing (the engine verifies the
  /// payload itself, so this is informational).
  final String? sha256;

  /// Notes shown by the "what's new" dialog after the patch runs.
  final String? notes;

  /// The release page, shown as a secondary link.
  final String? pageUrl;

  /// When the patch was published.
  final DateTime? publishedAt;

  /// When true the patch is a fix the user should accept.
  final bool mandatory;

  /// The download URL, or null when it is not a valid `https` URL.
  Uri? get uri {
    final parsed = Uri.tryParse(url);
    if (parsed == null || parsed.scheme != 'https') return null;
    return parsed;
  }
}

/// Every patch advertised by `patch.json`, keyed by the host build it patches.
class PatchCatalog {
  /// Creates a catalog.
  const PatchCatalog(this.patches);

  /// Parses the on-disk catalog.
  ///
  /// Accepts the canonical `{"patches": {"<versionCode>": {…}}}` shape and a
  /// bare `{"<versionCode>": {…}}` map, so the format can evolve without
  /// breaking older clients. A malformed entry is skipped, never fatal.
  factory PatchCatalog.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return PatchCatalog.empty;
    final raw = json['patches'] ?? json;
    if (raw is! Map<String, dynamic>) return PatchCatalog.empty;

    final patches = <int, PatchManifest>{};
    for (final entry in raw.entries) {
      final value = entry.value;
      if (value is! Map<String, dynamic>) continue;
      try {
        final patch = PatchManifest.fromJson(
          value,
          fallbackBaseVersionCode: int.tryParse(entry.key),
        );
        patches[patch.baseVersionCode] = patch;
      } on PatchException {
        // Skip only the bad entry.
      }
    }
    return PatchCatalog(patches);
  }

  /// A catalog with nothing in it (no `patches` release yet, or an empty one).
  static const PatchCatalog empty = PatchCatalog(<int, PatchManifest>{});

  /// The build number → patch map, exactly as published.
  final Map<int, PatchManifest> patches;

  /// The patch to install on [installedVersionCode], or null when there is
  /// none newer than [acceptedSeq].
  PatchManifest? candidateFor({
    required int installedVersionCode,
    required int acceptedSeq,
  }) {
    final patch = patches[installedVersionCode];
    if (patch == null) return null;
    if (patch.uri == null) return null;
    if (patch.seq <= acceptedSeq) return null;
    return patch;
  }
}

String? _firstString(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final Object? value = map[key];
    if (value is String && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

int? _firstInt(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final Object? value = map[key];
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      final parsed = int.tryParse(value.trim());
      if (parsed != null) return parsed;
    }
  }
  return null;
}

bool? _firstBool(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    final Object? value = map[key];
    if (value is bool) return value;
    if (value is String) {
      if (value == 'true') return true;
      if (value == 'false') return false;
    }
  }
  return null;
}
