/// Version and manifest model for in-app updates.
///
/// Pure Dart so the comparison rules are unit-tested without Flutter, network
/// or Android. The repository only ever hands a validated manifest to the app.
library;

/// Raised when every update source failed to answer.
class UpdateException implements Exception {
  /// Creates an [UpdateException] with a human-readable [message].
  const UpdateException(this.message);

  /// What went wrong, joined across the sources that were tried.
  final String message;

  @override
  String toString() => 'UpdateException: $message';
}

/// Where a release was discovered. The waterfall can grow new sources later.
enum UpdateSource { github, atom }

/// A parsed semantic version with the optional Android build number.
class AppVersion implements Comparable<AppVersion> {
  /// Creates a version.
  const AppVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.build = 0,
  });

  /// Major component.
  final int major;

  /// Minor component.
  final int minor;

  /// Patch component.
  final int patch;

  /// Android `versionCode` when known; 0 otherwise.
  final int build;

  static final RegExp _pattern = RegExp(r'^v?(\d+)\.(\d+)\.(\d+)(?:\+(\d+))?');

  /// Parses `1.2.3`, `v1.2.3` or `1.2.3+45`, or null when unparseable.
  static AppVersion? tryParse(String raw) {
    final match = _pattern.firstMatch(raw.trim());
    if (match == null) return null;
    return AppVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: match.group(4) == null ? 0 : int.parse(match.group(4)!),
    );
  }

  /// The same version without the Android build number.
  AppVersion get withoutBuild =>
      AppVersion(major: major, minor: minor, patch: patch);

  /// The same marketing version with [build] attached.
  AppVersion withBuild(int build) =>
      AppVersion(major: major, minor: minor, patch: patch, build: build);

  /// The `major.minor.patch` label, without a leading `v`.
  String get label => '$major.$minor.$patch';

  @override
  int compareTo(AppVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return build.compareTo(other.build);
  }

  /// Whether this version is strictly newer than [other].
  bool isNewerThan(AppVersion other) => compareTo(other) > 0;

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.build == build;

  @override
  int get hashCode => Object.hash(major, minor, patch, build);

  @override
  String toString() => build > 0 ? '$label+$build' : label;
}

/// Everything the UI needs to describe and link to a release.
class UpdateManifest {
  /// Creates a manifest.
  const UpdateManifest({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    this.notes,
    this.pageUrl,
    this.publishedAt,
    this.mandatory = false,
  });

  /// Builds a manifest from any of the known JSON shapes (our `update.json`,
  /// a GitHub release object, or a future manifest table).
  factory UpdateManifest.fromJson(
    Map<String, dynamic> json, {
    String? fallbackApkUrl,
    String? fallbackPageUrl,
  }) {
    final versionName =
        _firstString(json, const [
          'versionName',
          'version_name',
          'version',
          'tag_name',
        ]) ??
        '';
    if (versionName.isEmpty) {
      throw const UpdateException('manifest has no version name');
    }

    final apkUrl =
        _firstString(json, const [
          'apkUrl',
          'apk_url',
          'downloadUrl',
          'download_url',
          'url',
        ]) ??
        fallbackApkUrl ??
        '';
    if (apkUrl.isEmpty) {
      throw const UpdateException('manifest has no APK url');
    }

    final published = _firstString(json, const [
      'publishedAt',
      'published_at',
      'created_at',
    ]);

    return UpdateManifest(
      versionName: versionName.replaceFirst(RegExp('^v'), ''),
      versionCode:
          _firstInt(json, const [
            'versionCode',
            'version_code',
            'buildNumber',
            'build_number',
          ]) ??
          0,
      apkUrl: apkUrl,
      notes: _firstString(json, const [
        'notes',
        'notes_ar',
        'releaseNotes',
        'release_notes',
        'body',
      ]),
      pageUrl:
          _firstString(json, const [
            'pageUrl',
            'page_url',
            'html_url',
            'htmlUrl',
          ]) ??
          fallbackPageUrl,
      publishedAt: published == null ? null : DateTime.tryParse(published),
      mandatory: _firstBool(json, const ['mandatory', 'force']) ?? false,
    );
  }

  /// Builds a manifest from a GitHub `releases` API object.
  factory UpdateManifest.fromGitHubRelease(
    Map<String, dynamic> release, {
    String? updateManifestApkUrl,
    String? updateManifestVersionName,
  }) {
    final tag = _firstString(release, const ['tag_name', 'name']) ?? '';
    final assets = listOfMaps(release['assets']);

    String? apkUrl;
    for (final asset in assets) {
      final name = _firstString(asset, const ['name']);
      final url = _firstString(asset, const ['browser_download_url', 'url']);
      if (name == null || url == null) continue;
      if (name.endsWith('.apk') && name.contains('arm64-v8a')) {
        apkUrl = url;
        break;
      }
      if (name.endsWith('.apk')) apkUrl ??= url;
    }

    final published = _firstString(release, const [
      'published_at',
      'created_at',
    ]);

    return UpdateManifest(
      versionName: (updateManifestVersionName ?? tag).replaceFirst(
        RegExp('^v'),
        '',
      ),
      versionCode: 0,
      apkUrl: updateManifestApkUrl ?? apkUrl ?? '',
      notes: _firstString(release, const ['body', 'name']),
      pageUrl: _firstString(release, const ['html_url']),
      publishedAt: published == null ? null : DateTime.tryParse(published),
    );
  }

  /// Marketing version, e.g. `0.1.0`.
  final String versionName;

  /// Android `versionCode` when known; 0 otherwise.
  final int versionCode;

  /// Direct HTTPS link to the APK.
  final String apkUrl;

  /// Release notes shown in the dialog.
  final String? notes;

  /// The release page on GitHub, shown as a secondary link.
  final String? pageUrl;

  /// When the release was published.
  final DateTime? publishedAt;

  /// When true the dialog cannot be dismissed without updating.
  final bool mandatory;

  /// The parsed [versionName], or null when it is not a semantic version.
  AppVersion? get version => AppVersion.tryParse(versionName);

  /// True when this release should replace [installed].
  ///
  /// Semantic version wins; the Android build number breaks ties so a rebuilt
  /// APK with the same marketing version can still be delivered.
  bool isNewerThan(AppVersion installed) {
    final release = version;
    if (release == null) return false;

    final semantic = release.withoutBuild.compareTo(installed.withoutBuild);
    if (semantic != 0) return semantic > 0;

    final releaseBuild = versionCode > 0 ? versionCode : release.build;
    return releaseBuild > installed.build;
  }
}

/// A discovered release and the source that produced it.
class UpdateCheck {
  /// Creates a check result.
  const UpdateCheck({required this.manifest, required this.source});

  /// The release found.
  final UpdateManifest manifest;

  /// Where it came from.
  final UpdateSource source;
}

/// The outcome of one successful check.
///
/// A check can succeed without finding anything new in two ways, and the UI
/// must not confuse them with a failure:
///
/// * [check] is null and [notModified] is false — every source answered and no
///   release exists yet.
/// * [notModified] is true — GitHub answered `304`, so the release list has not
///   changed since the stored ETag. This cost zero API quota.
class UpdateCheckResult {
  /// Creates a result, optionally carrying a release or an ETag.
  const UpdateCheckResult({this.check, this.etag, this.notModified = false});

  /// A successful check that found nothing because the list was unchanged.
  const UpdateCheckResult.notModified({this.etag})
    : check = null,
      notModified = true;

  /// The release found, if any.
  final UpdateCheck? check;

  /// ETag to persist for the next conditional request.
  final String? etag;

  /// Whether GitHub answered `304`.
  final bool notModified;

  /// Whether a release was found.
  bool get hasRelease => check != null;
}

/// Converts a decoded JSON list into maps, ignoring anything else.
List<Map<String, dynamic>> listOfMaps(Object? value) {
  if (value is! List<Object?>) return const <Map<String, dynamic>>[];
  return <Map<String, dynamic>>[
    for (final entry in value)
      if (entry is Map<String, dynamic>)
        entry
      else if (entry is Map<Object?, Object?>)
        entry.cast<String, dynamic>(),
  ];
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
