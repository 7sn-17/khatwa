import 'package:flutter_test/flutter_test.dart';
import 'package:khatwa/features/updates/domain/update_manifest.dart';

void main() {
  test('parses our update.json manifest', () {
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '0.2.0',
      'versionCode': 5,
      'apkUrl': 'https://e/Khatwa.apk',
      'notes': 'ملاحظات',
      'pageUrl': 'https://e/tag',
      'publishedAt': '2026-12-07T00:00:00Z',
    });

    expect(manifest.versionName, '0.2.0');
    expect(manifest.versionCode, 5);
    expect(manifest.notes, 'ملاحظات');
    expect(manifest.version?.label, '0.2.0');
    expect(manifest.publishedAt, isNotNull);
  });

  test('a release is newer by versionCode when the version matches', () {
    final installed = AppVersion.tryParse('0.1.0+1')!;
    final manifest = UpdateManifest.fromJson(const {
      'versionName': '0.1.0',
      'versionCode': 2,
      'apkUrl': 'https://e/Khatwa.apk',
    });

    expect(manifest.isNewerThan(installed), isTrue);
  });

  test('the GitHub fallback prefers the arm64 APK asset', () {
    final manifest = UpdateManifest.fromGitHubRelease(const {
      'tag_name': 'v0.3.0',
      'html_url': 'https://e/tag',
      'assets': [
        {
          'name': 'app-armeabi-v7a-release.apk',
          'browser_download_url': 'https://e/a7.apk',
        },
        {
          'name': 'app-arm64-v8a-release.apk',
          'browser_download_url': 'https://e/a64.apk',
        },
      ],
    });

    expect(manifest.apkUrl, 'https://e/a64.apk');
    expect(manifest.versionName, '0.3.0');
  });
}
