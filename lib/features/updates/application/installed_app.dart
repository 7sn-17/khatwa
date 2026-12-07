import 'package:khatwa/features/updates/domain/update_manifest.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'installed_app.g.dart';

/// The running build's version: the marketing version plus the Android build
/// number, so a rebuilt APK with the same version can still be delivered.
@riverpod
Future<AppVersion> installedVersion(Ref ref) async {
  final info = await PackageInfo.fromPlatform();
  final version =
      AppVersion.tryParse(info.version) ??
      const AppVersion(major: 0, minor: 0, patch: 0);
  return version.withBuild(int.tryParse(info.buildNumber) ?? 0);
}
