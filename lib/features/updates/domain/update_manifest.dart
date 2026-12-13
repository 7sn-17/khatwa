/// Version and manifest model for in-app updates.
///
/// Pure Dart so the comparison rules are unit-tested without Flutter, network
/// or Android. The repository only ever hands a validated manifest to the app.
library;

import 'package:khatwa/features/updates/domain/android_abi.dart';

/// Raised when every update source failed to answer.
class UpdateException implements Exception {
  /// Creates an [UpdateException] with a human-readable [message].
  const UpdateException(this.message);

  /// What went wrong, joined across the sources that were tried.
  final String message;

  @override
  String toString() => 'UpdateException: $message';
}

/// Which mirror answered.
///
/// Internal bookkeeping only: it is never displayed, so the fallback mechanics
/// stay invisible to the user.
enum UpdateSource { github, jsdelivr, raw, supabase }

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
  String toString() => build > 0 ? '$label+$build' : label;
}

/// Everything the UI needs to describe and link to a release.
class UpdateManifest {
  /// Creates a manifest.
  const UpdateManifest({
    required this.versionName,
    required this.versionCode,
    required this.apkUrl,
    this.apkUrls = const <String, String>{},
    this.notes,
    this.pageUrl,
    this.publishedAt,
    this.mandatory = false,
  });

  /// Builds a manifest from any of the known JSON shapes (our `update.json`,
  /// a GitHub release object, or a future manifest table).
  ///
  /// [abi] is the architecture of the device this manifest is being read for:
  /// [apkUrl] comes out already resolved to the APK that device can install
  /// (see [apkFor]). It defaults to the running process's own architecture, and
  /// is a parameter purely so the rules can be tested for both a 64-bit and a
  /// 32-bit device.
  factory UpdateManifest.fromJson(
    Map<String, dynamic> json, {
    AndroidAbi? abi,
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

    final genericApkUrl =
        _firstString(json, const [
          'apkUrl',
          'apk_url',
          'downloadUrl',
          'download_url',
          'url',
        ]) ??
        fallbackApkUrl ??
        '';
    final apkUrls = _firstStringMap(json, const [
      'apkUrls',
      'apk_urls',
      'apks',
    ]);
    if (genericApkUrl.isEmpty && apkUrls.isEmpty) {
      throw const UpdateException('manifest has no APK url');
    }

    // Resolved here, once, for this device: everything downstream — the dialog,
    // the download, the Profile row — then simply opens `apkUrl`. An empty
    // result means the release has no build for *this device*, which is not the
    // same thing as a broken document (the repository answers "up to date").
    final apkUrl =
        apkFor(
          genericUrl: genericApkUrl,
          urls: apkUrls,
          abi: abi ?? AndroidAbi.current(),
        ) ??
        '';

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
      apkUrls: apkUrls,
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
  ///
  /// [abi] selects which APK asset belongs to this device, exactly as
  /// [UpdateManifest.fromJson] does for the catalog (see [apkFor] and
  /// [_rankAsset]).
  factory UpdateManifest.fromGitHubRelease(
    Map<String, dynamic> release, {
    AndroidAbi? abi,
    String? updateManifestApkUrl,
    String? updateManifestVersionName,
  }) {
    final tag = _firstString(release, const ['tag_name', 'name']) ?? '';
    final assets = listOfMaps(release['assets']);
    final target = abi ?? AndroidAbi.current();

    String? best;
    var bestRank = -1;
    for (final asset in assets) {
      final name = _firstString(asset, const ['name']);
      final url = _firstString(asset, const ['browser_download_url', 'url']);
      if (name == null || url == null) continue;
      final rank = _rankAsset(name, target);
      if (rank > bestRank) {
        bestRank = rank;
        best = url;
      }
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
      apkUrl: updateManifestApkUrl ?? best ?? '',
      notes: _firstString(release, const ['body', 'name']),
      pageUrl: _firstString(release, const ['html_url']),
      publishedAt: published == null ? null : DateTime.tryParse(published),
    );
  }

  /// The APK a device of [abi] should install, or null when the release has
  /// none for it.
  ///
  /// [genericUrl] is the catalog's single-APK URL (`apkUrl`) — the 64-bit
  /// build — and [urls] is the per-architecture map CI writes (`apkUrls`). An
  /// explicit entry for [abi] always wins. A catalog that carries that map at
  /// all is **authoritative**: the release is describing its builds per
  /// architecture, so a missing entry means it has none for this device, and
  /// only a legacy single-APK catalog (no map) may fall back to [genericUrl]
  /// for a 64-bit device. Android refuses to install an APK without the
  /// device's own native libraries, so guessing would promise an update that
  /// can never install. "No APK" is the honest answer, and the repository reads
  /// it as "nothing for you" — which is exactly what lets a 32-bit-only release
  /// exist without offering 64-bit phones a file they would install over
  /// themselves.
  static String? apkFor({
    required String genericUrl,
    required Map<String, String> urls,
    required AndroidAbi abi,
  }) {
    final direct = urls[abi.catalogKey]?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    if (urls.isNotEmpty) return null;
    return abi.is64Bit && genericUrl.isNotEmpty ? genericUrl : null;
  }

  /// How well an APK asset [name] fits a device of [abi]: 2 for the device's
  /// own architecture, 1 for the 64-bit build the generic URL names, 0 for any
  /// other APK — and -1 for anything no device of this architecture can
  /// install, including every asset offered to a 32-bit device that is not
  /// itself 32-bit.
  static int _rankAsset(String name, AndroidAbi abi) {
    if (!name.endsWith('.apk')) return -1;
    if (abi.catalogKey.isNotEmpty && name.contains(abi.catalogKey)) return 2;
    if (!abi.is64Bit) return -1;
    return name.contains(AndroidAbi.arm64.catalogKey) ? 1 : 0;
  }

  /// Marketing version, e.g. `0.1.0`.
  final String versionName;

  /// Android `versionCode` when known; 0 otherwise.
  final int versionCode;

  /// Direct HTTPS link to the APK.
  final String apkUrl;

  /// The APKs this release publishes, keyed like [AndroidAbi.catalogKey]
  /// (`arm64-v8a`, `armeabi-v7a`). Empty when a release carries one APK.
  ///
  /// [apkUrl] is already resolved for the running device out of this map, so
  /// nothing downstream has to look here; it is kept so the choice can be
  /// re-made (a diagnostics view, a future in-app installer) and tested.
  final Map<String, String> apkUrls;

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
/// A check can succeed without finding anything new: [check] is null when every
/// mirror agreed that nothing is published. That is "up to date", not a
/// failure — only an unreadable document is an error (`UpdateFailure`).
class UpdateCheckResult {
  /// Creates a result.
  const UpdateCheckResult({this.check});

  /// The release found, if any.
  final UpdateCheck? check;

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

/// Reads a `{"<architecture>": "<url>"}` object, keeping only non-empty string
/// pairs. An older catalog has no such object at all, which is the empty map.
Map<String, String> _firstStringMap(
  Map<String, dynamic> map,
  List<String> keys,
) {
  for (final key in keys) {
    final Object? value = map[key];
    if (value is! Map) continue;
    final out = <String, String>{};
    for (final entry in value.entries) {
      final key0 = entry.key is String ? entry.key as String : null;
      final Object? value0 = entry.value;
      if (key0 == null || value0 is! String) continue;
      if (key0.trim().isEmpty || value0.trim().isEmpty) continue;
      out[key0.trim()] = value0.trim();
    }
    if (out.isNotEmpty) return out;
  }
  return const <String, String>{};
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
